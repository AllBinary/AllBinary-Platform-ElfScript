#!/usr/bin/env bash

# Checks the ElfScript files the ElfScript converter generated. The ElfScript files are the Goose converter's output
# translated to ElfScript, so a project is one program like Goose: the hand written runtime, the ElfScript sources of the
# dependencies (META-INF/elfscript/src of their jars) and this project are copied to one tree and
# ElfScriptProgramGenerator writes jprogram.elf (every file, method dispatchers, field accessors, stubs for classes of
# dependencies Maven does not add, which are reported, then class ids, globals, literals and the run). ElfScript looks
# function names up only when a line runs (an undefined function is a [warn] line of code that runs, an unset global is ""
# and a call with another argument count is never reported), so the generator checks the program statically: missing
# classes, unresolved members, undefined functions, argument counts, undeclared names, literal keys, duplicate functions,
# reserved names, inexact number literals. Then HelloElf.exe (ElfScript 0.7) runs the program: it compiles the whole file
# first (a syntax error or a local read before it is set is an [error] line), then runs the runtime setup and every static
# initializer, then prints "ElfScript program initialized". HelloElf.exe exits 0 even after an error, so an [error] line,
# an "Unable to find function" or "Unknown command" line, a missing "ElfScript program initialized" line, a nonzero exit
# (a crash, such as a call depth past ~350 frames) or the timeout (exit 124) fails the module. A static initializer that
# leaves a Java exception is reported ("ElfScript static initializer X__clinit left exception E", every such line goes to
# the build log) and the exception is reset, so it does not fail the module (Tier 3, as Ring and PocketLang); the run ends
# with "ElfScript static initializers run: N (K left an exception)", and a missing count line fails the module too. A later
# function equal to an earlier one up to its %p_/%l_ names (two Java overloads of the same Goose kinds) is dropped by the
# generator with a "same function defined twice" note; any other duplicate fails.
# HelloElf.exe needs the MinGW runtime DLLs (C:/AIOGnuCOBOL/mingw64/bin on PATH; ELFSCRIPT_DLLS overrides the folder).
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error
# compiler: HelloElf.exe (ELFSCRIPT_EXE in the environment overrides it); flags: the run's timeout in seconds
# Nothing is deleted: the build writes into a fresh target folder; the short copy of the tree is a new /tmp/elfscript_trees
# folder for each build.

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
compiler="$(cygpath -u "${ELFSCRIPT_EXE:-$6}")"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}"
run_seconds="${compiler_flags[0]:-600}"
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/elfscript/ElfScriptProgramGenerator.java"

if [ ! -d "$source_dir" ]; then
    echo "No ElfScript sources: $source_dir"
    exit 0
fi
tree="$object_dir/tree"
mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$tree"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"
cp -R "$runtime_dir/." "$tree/"
if [ -d "$dependency_dir/src" ]; then
    cp -R "$dependency_dir/src/." "$tree/"
fi
# A file more dependency modules have: the one of a module that is not a No*/Null*/None* stub, else the one with more
# functions (a superset satisfies code written against the smaller one), as for Goose
if [ -d "$dependency_dir/modules" ]; then
    perl -e '
        use strict;
        my ($modules, $target) = @ARGV;
        my %candidates;
        opendir(my $dir, $modules) or exit 0;
        my @names = sort grep { !/^\./ && -d "$modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@names) {
            my @stack = ("");
            while (@stack) {
                my $relative = shift @stack;
                my $path = $relative eq "" ? "$modules/$module" : "$modules/$module/$relative";
                if (-d $path) {
                    opendir(my $sub, $path) or next;
                    push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($sub);
                    closedir($sub);
                } elsif ($relative =~ /.elf$/) {
                    push @{$candidates{$relative}}, $module;
                }
            }
        }
        sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
        sub members {
            my ($file) = @_;
            open(my $in, "<", $file) or return 0;
            my $count = 0;
            while (my $line = <$in>) { $count++ if $line =~ /^function [A-Za-z_]/; }
            close($in);
            return $count;
        }
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print "ElfScript duplicate file $relative: using $best (of @list)\n";
            system("cp", "$modules/$best/$relative", "$target/$relative");
        }
    ' "$dependency_dir/modules" "$tree"
fi
cp -R "$source_dir/." "$tree/"
echo "ElfScript files: $(find "$source_dir" -type f -name '*.elf' | wc -l)"

# A deep project folder plus a deep package can pass the Windows 260 character path limit, so the program is made in a
# short copy of the tree (a new folder of /tmp/elfscript_trees, not deleted: its jprogram.elf is the program that ran)
mkdir -p /tmp/elfscript_trees
short_tree="$(mktemp -d /tmp/elfscript_trees/elfXXXXXX)"
cp -R "$tree/." "$short_tree/"
cd "$short_tree" || exit 1
generated="$(java "$generator" . jprogram.elf)" || { echo "$generated"; exit 1; }
echo "$generated"
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^// j(class|interface) [A-Za-z0-9_]+" -r --include='*.elf' . | sed 's/^.* //' | sort -u > "$object_dir/defined.txt"
cp jprogram.elf "$object_dir/"
echo "ElfScript program tree: $short_tree"

errors=0
# A class no file of the program defines (an optional dependency of a dependency or a Java library class the runtime
# does not have), a member or virtual method no class of the program has, a function no file defines or called with
# another argument count, an undeclared name, a missing literal, a duplicate function, a reserved name or a syntax
# finding: the module fails
findings="$(echo "$generated" | grep -c -E '^ElfScript (missing class|unresolved|undefined function|arity|undeclared|missing literal|syntax|duplicate function|reserved|findings not shown):')"
errors=$((errors + findings))
# The run (stdin closed): the compile of the whole program, the runtime setup, the String literals and every static
# initializer. An [error] line, an undefined function or command line fails the run even though HelloElf.exe exits 0 (a
# timeout exits 124, a crash is nonzero). HelloElf.exe runs in the tree folder (a relative program path).
dlls="$(cygpath -u "${ELFSCRIPT_DLLS:-C:/AIOGnuCOBOL/mingw64/bin}")"
output="$(cd "$short_tree" && PATH="$dlls:$PATH" timeout "$run_seconds" "$compiler" jprogram.elf < /dev/null 2>&1)"
status=$?
echo "$output" | grep -v -E "^ElfScript static initializer" | head -60
# Every reset static initializer exception and the count line reach the build log
echo "$output" | grep -E "^ElfScript static initializer"
problems='\[error\]|Unable to find function|Unknown command|Unable to find object'
if [ "$status" != "0" ] || echo "$output" | grep -q -E "$problems" || ! echo "$output" | grep -q "^ElfScript static initializers run: " || ! echo "$output" | grep -q "^ElfScript program initialized"; then
    echo "$output" | grep -E "$problems" | head -5
    errors=$((errors + 1))
fi
if [ "$errors" = "0" ]; then
    echo "ElfScript checked: $artifact"
    exit 0
fi
echo "ElfScript errors: $errors (generator findings $findings, ElfScript run exit $status)"
echo "ElfScript build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
