#!/usr/bin/env bash

# Own converter and runtime (2026-12): the ElfScript files now come from the ElfScript converter's own XSL (converter/elfscript),
# not from the Goose output translated as said below, and the runtime class files in workelfscript J2SEForElfScriptLibraryElfScriptM are
# ElfScript source (the Goose route that first made them is retired: planned_language_build/elfscript/retired_goose_route).
# Checks the ElfScript files the ElfScript converter generated. The ElfScript files were once the Goose converter's output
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
# ElfScript integration s1 (2026-12-13, PocketLang/XD Pascal/ASM s1 standard): the generator prints "ElfScript static
# initializers to run: N key K" (K random per generation) and the run ends with "ElfScript run key: K" and "ElfScript
# static initializers run: N (L left an exception)"; the module fails unless these are the LAST TWO non-empty run lines
# with the generator's N and K and L equal to the reported exceptions. HelloElf.exe's quit() does not stop a program, so
# a System.exit (jr_exit prints "ElfScript exit N") fails the module, and so does any [error] or [warn] line (a built-in
# called with a wrong argument count is only a [warn] line). CR is removed from java's and HelloElf.exe's output first. A
# class file several dependency modules have is the chosen file plus the functions it lacks from the others with the same
# "// jfield" line (PocketLang newt4). newt2: a program over the generator's line limit runs only the functions its top
# level reaches (run timeout at least 1800 s) and every function is compiled by the generator's check parts jcheck_K.elf.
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
            # ElfScript integration s1 (PocketLang newt4): the functions the chosen file lacks come from the other files of
            # the class with the same "// jfield" line (in list order), with their String literal lines and the top level
            # globals the chosen file has not: variant modules of one class (TempBase TsUtil has intBitsToFloat, the
            # NoneOnly one getByteArray) are all on the Java class path, and the one program needs every function code of
            # any of them calls
            open(my $in, "<", "$modules/$best/$relative") or next;
            my @lines = <$in>;
            close($in);
            my %have;
            my %literals;
            my %globals;
            my $fields = "";
            my $inDef = 0;
            for my $line (@lines) {
                $have{lc($1)} = 1 if $line =~ /^function ([A-Za-z_][A-Za-z0-9_]*)\(/;
                $literals{$1} = 1 if $line =~ /^\/\/\@jlsc (\S+)/;
                if ($line =~ /^\/\/ jfield (.*?)\r?$/) { $fields = $1; }
                $inDef = 1 if $line =~ /^function /;
                $globals{lc($1)} = 1 if !$inDef && $line =~ /^\$([A-Za-z_][A-Za-z0-9_]*) = /;
                $inDef = 0 if $line =~ /^\}\r?$/;
            }
            my $added = 0;
            my @extra;
            for my $module (@list) {
                next if $module eq $best;
                open(my $other, "<", "$modules/$module/$relative") or next;
                my @otherLines = <$other>;
                close($other);
                my $otherFields = "";
                for my $line (@otherLines) { if ($line =~ /^\/\/ jfield (.*?)\r?$/) { $otherFields = $1; } }
                next if $otherFields ne $fields;
                my $copying = 0;
                my $otherInDef = 0;
                for my $line (@otherLines) {
                    if ($copying) {
                        push @extra, $line;
                        if ($line =~ /^\}\r?$/) { $copying = 0; $otherInDef = 0; }
                        next;
                    }
                    $otherInDef = 1 if $line =~ /^function /;
                    $otherInDef = 0 if $line =~ /^\}\r?$/;
                    if (!$otherInDef && $line =~ /^\$([A-Za-z_][A-Za-z0-9_]*) = / && !$globals{lc($1)}) {
                        $globals{lc($1)} = 1;
                        push @extra, $line;
                        next;
                    }
                    if ($line =~ /^function ([A-Za-z_][A-Za-z0-9_]*)\(/ && !$have{lc($1)}) {
                        $have{lc($1)} = 1;
                        $added++;
                        push @extra, "// from $module\n", $line;
                        $copying = 1;
                    } elsif ($line =~ /^\/\/\@jlsc (\S+)/ && !$literals{$1}) {
                        $literals{$1} = 1;
                        push @extra, $line;
                    }
                }
            }
            open(my $out, ">", "$target/$relative") or next;
            print $out @lines;
            print $out "\n" if @lines && $lines[-1] !~ /\n$/;
            print $out @extra if $added > 0;
            close($out);
            print "ElfScript duplicate file $relative: using $best (of @list)" . ($added > 0 ? ", $added more functions of the others" : "") . "\n";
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
generated="$(java "$generator" . jprogram.elf 2>&1 | tr -d '\r'; exit "${PIPESTATUS[0]}")" || { echo "$generated"; echo "ElfScript build failed: $artifact (generator)" >&2; exit 1; }
echo "$generated"
to_run=""
run_key=""
to_run_line="$(echo "$generated" | grep -E '^ElfScript static initializers to run: [0-9]+ key [0-9a-z]+$' | tail -1)"
if [[ "$to_run_line" =~ ^ElfScript\ static\ initializers\ to\ run:\ ([0-9]+)\ key\ ([0-9a-z]+)$ ]]; then
    to_run="${BASH_REMATCH[1]}"
    run_key="${BASH_REMATCH[2]}"
fi
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^// j(class|interface) [A-Za-z0-9_]+" -r --include='*.elf' . | grep -o -E '[A-Za-z0-9_]+$' | sort -u > "$object_dir/defined.txt"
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
# ElfScript integration s1 (newt2): a split program (over the generator's line limit; the microemu-javase-swt program ran
# 414 s of its 600 s) gets at least 1800 s (ELFSCRIPT_SPLIT_RUN_SECONDS) for its run
if ls "$short_tree"/jcheck_*.elf > /dev/null 2>&1 && [ "$run_seconds" -lt "${ELFSCRIPT_SPLIT_RUN_SECONDS:-1800}" ]; then
    run_seconds="${ELFSCRIPT_SPLIT_RUN_SECONDS:-1800}"
fi
output="$(cd "$short_tree" && PATH="$dlls:$PATH" timeout "$run_seconds" "$compiler" jprogram.elf < /dev/null 2>&1 | tr -d '\r'; exit "${PIPESTATUS[0]}")"
status=$?
echo "$output" | grep -v -E "^ElfScript static initializer" | head -60
# Every reset static initializer exception reaches the build log
echo "$output" | grep -E "^ElfScript static initializer [A-Za-z0-9_]+ left exception "
# ElfScript integration s1: any [error] or [warn] line, an undefined function / command / object line, a System.exit
# (jr_exit's "ElfScript exit N": HelloElf.exe's quit() does not stop the program), a nonzero exit or a timeout fails
problems='^\[(error|warn)\]|Unable to find function|Unknown command|Unable to find object|^ElfScript exit '
if [ "$status" != "0" ] || echo "$output" | grep -q -E "$problems" || ! echo "$output" | grep -q "^ElfScript program initialized$"; then
    echo "$output" | grep -E "$problems" | head -5
    echo "ElfScript run failed: exit $status"
    errors=$((errors + 1))
fi
# ElfScript integration s1 (newt2): a program the generator split (over its line limit: microemu-javase-swt) runs only the
# functions its top level reaches; every function is compiled by the check parts jcheck_K.elf, each of which must exit 0,
# print no [error]/[warn]/Unknown command/Unable to find line and end with "ElfScript check part K compiled"
for check_part in $(cd "$short_tree" && ls jcheck_*.elf 2>/dev/null | sort -V); do
    part_number="${check_part#jcheck_}"
    part_number="${part_number%.elf}"
    part_output="$(cd "$short_tree" && PATH="$dlls:$PATH" timeout "$run_seconds" "$compiler" "$check_part" < /dev/null 2>&1 | tr -d '\r'; exit "${PIPESTATUS[0]}")"
    part_status=$?
    part_last="$(echo "$part_output" | grep -v -E '^[[:space:]]*$' | tail -1)"
    if [ "$part_status" != "0" ] || echo "$part_output" | grep -q -E "$problems" || [ "$part_last" != "ElfScript check part $part_number compiled" ]; then
        echo "$part_output" | grep -E "$problems" | head -5
        echo "ElfScript check: check part $check_part failed (exit $part_status, last line: $part_last)"
        errors=$((errors + 1))
    else
        echo "ElfScript check part $part_number compiled ($check_part)"
    fi
done
# The last two non-empty lines of the run: the run key line and the count line with the generator's N and K
last_two="$(echo "$output" | grep -v -E '^[[:space:]]*$' | tail -2)"
key_line="$(echo "$last_two" | head -1)"
count_line="$(echo "$last_two" | tail -1)"
reported="$(echo "$output" | grep -c -E '^ElfScript static initializer [A-Za-z0-9_]+ left exception ')"
if [ -z "$to_run" ] || [ -z "$run_key" ]; then
    echo "ElfScript check: the generator printed no \"ElfScript static initializers to run: N key K\" line"
    errors=$((errors + 1))
elif [ "$key_line" != "ElfScript run key: $run_key" ] || [ "$count_line" != "ElfScript static initializers run: $to_run ($reported left an exception)" ]; then
    echo "ElfScript check: the run did not end with \"ElfScript run key: <generator key>\" and \"ElfScript static initializers run: $to_run ($reported left an exception)\""
    echo "ElfScript check: last lines were: $key_line | $count_line"
    errors=$((errors + 1))
fi
if [ "$errors" = "0" ]; then
    echo "$count_line"
    echo "ElfScript checked: $artifact"
    exit 0
fi
echo "ElfScript errors: $errors (generator findings $findings, ElfScript run exit $status)"
echo "ElfScript build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
