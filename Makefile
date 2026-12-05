# bashful: bash -> LLVM IR compiler, written in bash and compiled by itself, + the embedded C runtime
RT      := $(CURDIR)/runtime
OPT     := -O2
PREFIX  ?= /usr/local
BINDIR  ?= $(PREFIX)/bin
DATADIR ?= $(PREFIX)/share/bashful
SRCS    := compiler/util.sh compiler/parser.sh compiler/check.sh compiler/emit.sh compiler/arith.sh \
           compiler/test.sh compiler/gen.sh compiler/compile.sh compiler/rtlink.sh compiler/readline.sh compiler/repl.sh compiler/main.sh
SHLIB   := $(wildcard shlib/*.sh)
RTSRCS  := $(wildcard runtime/*.c runtime/*.h runtime/*.def)

all: bashful

# the compiler as one bash script (bashful compiles a single file: there is no `source`)
# (shlib/NAME.sh, the builtins written in bash, become SHLIB_NAME='<source>')
# $(call gen_script,RUNTIME_DIR): writes $@
define gen_script
	@mkdir -p $(@D)
	@{ printf '#!/usr/bin/env bash\n# bashful compiler: generated from compiler/*.sh by make\n'; \
	  printf "RUNTIME_DIR='%s'\nOPT='%s'\n" '$(1)' '$(OPT)'; \
	  for f in $(SHLIB); do n=$${f##*/}; printf "SHLIB_%s='" "$${n%.sh}"; sed "s/'/'\\\\''/g" "$$f"; printf "'\n"; done; \
	  cat $(SRCS); printf 'main "$$@"\n'; } > $@.tmp
	@chmod +x $@.tmp && mv $@.tmp $@
endef

build/bashful.sh: $(SRCS) $(SHLIB) Makefile
	$(call gen_script,$(RT))

# stage 1: the previous native compiler (if there is a working one) or, from scratch, the system bash running
#          the compiler on its own source (slow: bash is quadratic on long strings)
# stage 2: the new compiler compiles itself
bashful: build/bashful.sh $(RTSRCS)
	@if [ -x ./bashful ] && ./bashful --strict -q build/bashful.sh -o build/stage1 2> /dev/null; then \
		echo "stage 1: compiled by the previous ./bashful"; \
	else \
		echo "stage 1: compiled by bash (bootstrap, takes a minute or two)"; \
		bash build/bashful.sh --strict -q build/bashful.sh -o build/stage1; \
	fi
	./build/stage1 --strict -q build/bashful.sh -o build/stage2
	@mv build/stage2 $@ && rm -f build/stage1

# from scratch, with nothing but bash and clang
bootstrap:
	rm -f bashful
	$(MAKE) bashful

# self-hosting check: the native compiler must generate exactly the IR the bash-interpreted one generates
selfcheck: bashful
	bash build/bashful.sh --strict --emit-ir build/bashful.sh -o build/stage0.ll
	./bashful --strict --emit-ir build/bashful.sh -o build/stage1.ll
	cmp build/stage0.ll build/stage1.ll && echo "selfcheck: stage0 and stage1 generate identical IR"

# correctness cases + benchmarks: every script must produce exactly what bash produces
test: bashful
	./tests/bench.sh tests/cases tests/bench

bench: bashful
	./tests/bench.sh -n 3 tests/bench

# how long compiling takes (binaries are not run)
compile-bench: bashful
	./tests/compile_bench.sh -n 5 tests/bench

# the installed compiler reads the runtime from $(DATADIR)/runtime instead of this tree
# (rebuilt every time: PREFIX may differ from the last install; compiled by ./bashful, so it is quick)
build/install/bashful.sh: FORCE
	$(call gen_script,$(DATADIR)/runtime)

build/install/bashful: build/install/bashful.sh bashful
	./bashful --strict -q $< -o $@

install: build/install/bashful
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(DATADIR)/runtime
	install -m 644 $(RTSRCS) $(DESTDIR)$(DATADIR)/runtime/
	install -m 755 build/install/bashful $(DESTDIR)$(BINDIR)/bashful

uninstall:
	rm -f $(DESTDIR)$(BINDIR)/bashful
	rm -rf $(DESTDIR)$(DATADIR)

clean:
	rm -rf bashful bashful.tmp build

.PHONY: all bootstrap selfcheck test bench compile-bench install uninstall clean FORCE
