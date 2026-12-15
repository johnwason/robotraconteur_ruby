#!/usr/bin/env python3
"""Post-processes the SWIG Ruby wrapper (RobotRaconteurRuby_wrap.cxx).

1. Director methods are called by the Robot Raconteur core from any thread,
   usually one that is not a Ruby thread or does not hold the GVL. Every
   SwigDirector_<Class>::<method> body is wrapped as

       RET SwigDirector_X::m(ARGS) {
         return rrrb::CallWithGvl< RET >::call([&]() -> RET {
           BODY
         });
       }

   so it runs holding the GVL on a Ruby thread (see swig/rrrb_support.h).
   Constructors, destructors and the swig_* helpers are left alone.
   Methods in NOTHROW (called from shared_ptr deleters) swallow errors.
   SWIG's local "args" is renamed to swig_bargs (parameters may be called args).

2. Strings returned from C++ (std::string, char*) become UTF-8 Ruby Strings
   instead of ASCII-8BIT (Robot Raconteur strings are UTF-8).

Usage: postprocess_ruby.py <wrap.cxx>   (rewritten in place)
"""
import re
import sys

DIRECTOR_DEF = re.compile(
    r"^(?P<ret>[A-Za-z_][^\n;{}()]*?)\s*\b(?P<cls>SwigDirector_\w+)::(?P<meth>\w+)\((?P<args>[^\n]*)\)(?P<const>\s*const)?\s*\{\s*$"
)

# SWIG's director:except code declares a local "Swig::body_args args", which
# clashes with director method parameters named "args" (DispatchEvent,
# CallbackCall). Rename SWIG's local in every director body.
BODY_ARGS_SUBS = [
    (re.compile(r"\bSwig::body_args args\b"), "Swig::body_args swig_bargs"),
    (re.compile(r"(?<![\w.])args\.(recv|id|argc|argv)\b"), r"swig_bargs.\1"),
    (re.compile(r"&args\)"), "&swig_bargs)"),
]


def rename_body_args(line):
    for pat, rep in BODY_ARGS_SUBS:
        line = pat.sub(rep, line)
    return line


# Called from destructors/deleters (ReleaseDirector): must never throw, also
# not after the callback dispatcher stopped at process exit.
NOTHROW = {"SwigDirector_RRNativeObjectHeapSupport::DeleteObject_i"}


def wrap_directors(lines):
    out = []
    i = 0
    n_wrapped = 0
    while i < len(lines):
        line = lines[i]
        m = DIRECTOR_DEF.match(line)
        if not m or m.group("meth") == m.group("cls") or m.group("meth").startswith("swig_"):
            out.append(line)
            i += 1
            continue
        ret = m.group("ret").strip()
        # body ends at the first line that is exactly "}" (SWIG formatting)
        j = i + 1
        while j < len(lines) and lines[j].rstrip("\n") != "}":
            j += 1
        if j >= len(lines):
            raise SystemExit("postprocess_ruby: unterminated director method at line %d" % (i + 1))
        body = [rename_body_args(b) for b in lines[i + 1 : j]]
        out.append(line)
        qname = "%s::%s" % (m.group("cls"), m.group("meth"))
        if qname in NOTHROW:
            if ret != "void":
                raise SystemExit("postprocess_ruby: NOTHROW method %s must return void" % qname)
            out.append("  try {\n")
            out.append("  rrrb::CallWithGvl< void >::call([&]() -> void {\n")
            out.extend(body)
            out.append("  });\n")
            out.append("  } catch (...) {}\n")
        else:
            out.append("  return rrrb::CallWithGvl< %s >::call([&]() -> %s {\n" % (ret, ret))
            out.extend(body)
            out.append("  });\n")
        out.append("}\n")
        n_wrapped += 1
        i = j + 1
    return out, n_wrapped


def main():
    path = sys.argv[1]
    with open(path) as f:
        lines = f.readlines()

    lines, n_wrapped = wrap_directors(lines)
    if n_wrapped == 0:
        raise SystemExit("postprocess_ruby: no director methods found")

    text = "".join(lines)
    old = "return rb_str_new(carray, static_cast< long >(size));"
    if text.count(old) != 1:
        raise SystemExit("postprocess_ruby: SWIG_FromCharPtrAndSize not found")
    text = text.replace(old, "return rb_utf8_str_new(carray, static_cast< long >(size));")

    with open(path, "w") as f:
        f.write(text)
    print("postprocess_ruby: wrapped %d director methods" % n_wrapped)


if __name__ == "__main__":
    main()
