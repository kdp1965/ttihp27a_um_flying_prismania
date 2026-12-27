SRCS = $(wildcard *.txt)
PNGS = $(SRCS:.txt=.png)

# The diagrams that also get a dark-theme render, NAME_dark.png, for GitHub's dark theme (the
# README chooses between the two with a <picture> element).  To add one, name it here.
DARK_PNGS = block_diag_dark.png

# The renderer: AscEE (ascee), Ken's ASCII-art to PNG/SVG generator, from PATH
ASCEE ?= ascee

all: $(PNGS) $(DARK_PNGS)

# NAME_dark.png comes from the same NAME.txt as NAME.png: "-t dark" overrides the theme the
# file names for itself.  The "-o" is needed: without it ascee names its output after the
# input and would write the dark picture over NAME.png.
%_dark.png: %.txt
	$(ASCEE) -t dark -f png -o $@ $<

%.png: %.txt
	$(ASCEE) -f png $<

info:
	@echo $(PNGS) $(DARK_PNGS)
