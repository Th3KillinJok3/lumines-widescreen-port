# Lumines widescreen port: J2ME jar -> standalone Android APK
#
#   make loader                 prepare the patched J2ME Loader fork
#   make jar JAR=/path/game.jar prepare the jar and inject wide art
#   make apk                    build out/Lumines-1.0-debug.apk
#   make install                adb install -r and launch
#   make JAR=/path/game.jar     all of the above in one go
#
# Options: NAME, ID, DIR, WIDTH, HEIGHT, WIDE, ICON, SCALE, VERSION
# See README.md for details. GNU make is optional: tools/port.ps1 does the work.

ifeq ($(OS),Windows_NT)
PWSH ?= powershell -NoProfile -ExecutionPolicy Bypass
else
PWSH ?= pwsh -NoProfile
endif

JAR     ?=
NAME    ?= Lumines
ID      ?=
DIR     ?=
WIDTH   ?= 240
HEIGHT  ?= 320
WIDE    ?= wide
ICON    ?=
SCALE   ?= auto
VERSION ?= 1.0
LOADER  ?= build/loader
OUT     ?= out

# Windows drops quoted empty arguments, so only pass optional flags when set.
ifneq ($(ID),)
ID_FLAG = -Id "$(ID)"
endif
ifneq ($(DIR),)
DIR_FLAG = -Dir "$(DIR)"
endif
ifneq ($(WIDE),)
WIDE_FLAG = -Wide "$(WIDE)"
endif
ifneq ($(ICON),)
ICON_FLAG = -Icon "$(ICON)"
endif

TOOL  = $(PWSH) -File tools/port.ps1
FLAGS = -Name "$(NAME)" $(ID_FLAG) $(DIR_FLAG) \
        -Width $(WIDTH) -Height $(HEIGHT) -Version "$(VERSION)" \
        $(WIDE_FLAG) $(ICON_FLAG) -Scale $(SCALE) \
        -Loader "$(LOADER)" -OutDir "$(OUT)"

.PHONY: all help loader jar apk install clean

all: loader jar apk
	@echo ""
	@echo "APK is in $(OUT)/. Run 'make install' to install it."

help:
	@echo "Lumines widescreen port"
	@echo ""
	@echo "  make loader                 clone/update the loader fork + overlay"
	@echo "  make jar JAR=game.jar       copy + patch the jar (WIDE=wide by default)"
	@echo "  make apk                    build the APK into $(OUT)/"
	@echo "  make install                adb install -r + launch"
	@echo "  make JAR=game.jar           loader + jar + apk"
	@echo ""
	@echo "Variables:"
	@echo "  JAR      path to your own game jar (required for jar/apk)"
	@echo "  NAME     app name (default: $(NAME))"
	@echo "  ID       application id (default: com.damndan.port.<name>)"
	@echo "  WIDE     folder of reconstructed backgrounds (default: wide)"
	@echo "           use WIDE= for the original 240x320 letterboxed mode"
	@echo "  WIDTH/HEIGHT  native game resolution (default: 240x320)"
	@echo "  ICON     optional square PNG for the launcher icon"
	@echo "  SCALE    auto|fill|fit|none (default: auto = fill with wide art)"
	@echo "  LOADER   loader checkout (default: build/loader)"
	@echo ""
	@echo "Without GNU make, run tools/port.ps1 directly; see README.md."

loader:
	$(TOOL) -Action loader $(FLAGS)

jar:
	$(TOOL) -Action jar -Jar "$(JAR)" $(FLAGS)

apk:
	$(TOOL) -Action apk $(FLAGS)

install:
	$(TOOL) -Action install -OutDir "$(OUT)"

clean:
	$(TOOL) -Action clean
