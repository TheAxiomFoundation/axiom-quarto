#!/usr/bin/env bash
# Validate the wordmark assets, then render test documents in every paper
# format with and without the wordmark and check each title block. Needs git,
# quarto, xelatex, lualatex, qpdf, xmllint, rsvg-convert, Poppler tools,
# ImageMagick's identify and compare, and Python 3 with pypdf ($PYTHON,
# default python3).
set -euo pipefail

if ! command -v lualatex >/dev/null || ! command -v qpdf >/dev/null; then
  echo "The LuaLaTeX PDF check requires lualatex and qpdf (Ubuntu packages texlive-luatex and qpdf)." >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
assets="$root/_extensions/axiom/assets"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
ok() { printf 'ok - %s\n' "$1"; }
not_ok() {
  printf 'not ok - %s\n' "$1"
  failures=$((failures + 1))
}
check() {
  local description="$1"
  shift
  if "$@"; then ok "$description"; else not_ok "$description"; fi
}
has() { grep -qF -- "$2" "$1"; }
has_line() { grep -qE -- "$2" "$1"; }
# Pandoc may wrap a long line inside interpolated text, so compare with
# whitespace runs collapsed.
has_flat() { tr -s '[:space:]' ' ' <"$1" | grep -qF -- "$2"; }
pdf_has_line() { pdftotext -f 1 -l 1 -raw "$1" - | grep -Fx -- "$2" >/dev/null; }
# Counts whole lines, so a span and a byline with the same text both count.
pdf_line_count() {
  local text
  text="$(pdftotext -f 1 -l 1 -raw "$1" -)" || return 1
  [[ "$(grep -cFx -- "$2" <<<"$text" || true)" == "$3" ]]
}
# Counts a phrase in page 1's text with whitespace runs collapsed, for
# pdftotext in its default, -layout or -raw mode.
pdftotext_count() {
  local text count
  text="$(pdftotext -f 1 -l 1 $3 "$1" -)" || return 1
  count="$(tr -s '[:space:]' ' ' <<<"$text" | grep -oF -- "$2" | wc -l | tr -d ' ')"
  printf '# pdftotext %s: %s\n' "${3:-default}" "$count"
  [[ "$count" == "$4" ]]
}
# The same count from pypdf, which ignores ActualText, in its plain or layout
# mode. Layout mode pads words with extra spaces, so the count collapses runs
# of whitespace first.
python="${PYTHON:-python3}"
pypdf_count() {
  local count
  count="$("$python" -c 'import re, sys
from pypdf import PdfReader
text = PdfReader(sys.argv[1]).pages[0].extract_text(extraction_mode=sys.argv[2])
print(re.sub(r"\s+", " ", text).count(sys.argv[3]))' "$1" "$3" "$2")" || return 1
  printf '# pypdf %s: %s\n' "$3" "$count"
  [[ "$count" == "$4" ]]
}
# Lists the URIs of link annotations, which pdftotext does not show.
pdf_has_url() { pdfinfo -url "$1" | grep -qF -- "$2"; }
# grep returns 1 for no match. Missing files and other read errors fail.
lacks() {
  local status=0
  grep -qF -- "$2" "$1" || status=$?
  [[ $status == 1 ]]
}

# The SVG assets must parse as XML; rsvg-convert and browsers reject
# malformed markup.
svgs=0
while IFS= read -r svg; do
  svgs=$((svgs + 1))
  check "$svg parses as XML" xmllint --noout "$root/$svg"
done < <(git -C "$root" ls-files '*.svg')
check "the repository tracks SVG assets to validate" test "$svgs" -gt 0

# The wordmark is the brand kit's file, unchanged: axiom-brand@8a738e0
# svg/wordmark/full/axiom-full-w350-gradient.svg, which axiom.org also serves
# as /logos/axiom-foundation.svg. Replacing it with a newer kit file means
# updating this blob id, rebuilding the PDF, and re-measuring the left padding
# that partials/title.tex trims and axiom.scss offsets.
kit_blob=721f9e8233cfd069f9e81623da743e9931aff6f3
check "axiom-wordmark.svg is the brand kit's full lockup" \
  test "$(git hash-object "$assets/axiom-wordmark.svg")" = "$kit_blob"

# The committed PDF must still be the conversion of the SVG. Rebuild it and
# rasterize both PDFs with the same pdftoppm, so antialiasing matches and any
# difference is content. A fresh conversion matches to the pixel, both on
# macOS and with Ubuntu 24.04's librsvg 2.58. On that runner (ImageMagick 6,
# Actions run 44377570542), 2% fuzz counts 0.28% of pixels as changed when
# FOUNDATION's F is dropped, 13% when one gradient stop shifts by 16 per
# channel, and 17% to 22% for the kit's flat amber and ink lockups; its w300
# and w400 lockups change the page size, which fails first. ImageMagick 7
# counts fewer (0.17% for the dropped F), so the bar is 0.1%. Each step fails
# closed: this runs under `if`, where `set -e` is off.
pdf_matches_svg() {
  local shipped="$assets/axiom-wordmark.pdf" shipped_size fresh_size
  local dimensions width height metric differing compare_status=0
  "$root/scripts/build-wordmark-pdf.sh" "$work/fresh.pdf" >/dev/null || return 1
  shipped_size="$(pdfinfo "$shipped" | sed -n 's/^Page size: *//p')" || return 1
  fresh_size="$(pdfinfo "$work/fresh.pdf" | sed -n 's/^Page size: *//p')" || return 1
  if [[ -z "$shipped_size" || "$shipped_size" != "$fresh_size" ]]; then
    printf '# page size: shipped %s, rebuilt %s\n' \
      "${shipped_size:-unknown}" "${fresh_size:-unknown}"
    return 1
  fi
  pdftoppm -singlefile -png -r 96 "$shipped" "$work/shipped" || return 1
  pdftoppm -singlefile -png -r 96 "$work/fresh.pdf" "$work/fresh" || return 1
  dimensions="$(identify -format '%w %h' "$work/shipped.png")" || return 1
  read -r width height <<< "$dimensions"
  metric="$(compare -metric AE -fuzz 2% "$work/shipped.png" "$work/fresh.png" null: 2>&1)" || compare_status=$?
  # ImageMagick uses 1 for a difference and 2 for an error.
  if ((compare_status > 1)); then
    printf '# compare failed: %s\n' "$metric"
    return 1
  fi
  read -r differing _ <<< "$metric"
  printf '# %s of %s pixels differ from a fresh conversion\n' "$differing" "$((width * height))"
  awk -v d="$differing" -v n="$((width * height))" \
    'BEGIN { exit !(d ~ /^[0-9]+(\.[0-9]+)?(e[+-]?[0-9]+)?$/ && n > 0 && d / n < 0.001) }'
}
check "axiom-wordmark.pdf matches a fresh conversion of the SVG" pdf_matches_svg

# The drift check rasterizes only the first page, so a second page or an
# embedded bitmap could pass it. The asset must stay one vector page.
pdf_is_one_vector_page() {
  local info pages listing images
  info="$(pdfinfo "$1")" || return 1
  pages="$(sed -n 's/^Pages: *//p' <<<"$info")"
  listing="$(pdfimages -list "$1")" || return 1
  # pdfimages prints a header and a dashed rule, then one row per image.
  images="$(awk 'rule { n++ } /^-+$/ { rule = 1 } END { print rule ? n + 0 : "unknown" }' <<<"$listing")"
  printf '# %s page(s), %s image(s)\n' "${pages:-unknown}" "$images"
  [[ "$pages" == 1 && "$images" == 0 ]]
}
check "axiom-wordmark.pdf is one vector page" pdf_is_one_vector_page "$assets/axiom-wordmark.pdf"

project="$work/project"
mkdir -p "$project"
cp -R "$root/_extensions" "$project/"
printf 'project:\n  type: default\n' >"$project/_quarto.yml"

render() {
  local log="$work/$1.log"
  if (cd "$project" && quarto render "$1/paper.qmd" -M keep-tex:true) >"$log" 2>&1; then
    ok "$1 renders"
  else
    not_ok "$1 renders"
    sed 's/^/    /' "$log"
    return 1
  fi
}

wordmark_path='../_extensions/axiom/assets/axiom-wordmark'
wordmark_tex="]{$wordmark_path.pdf}"
wordmark_html="<img class=\"axiom-wordmark\" src=\"$wordmark_path.svg\" alt=\"Axiom Foundation\">"
# The fallback byline; author affiliations print on their own line instead,
# which only the second pattern matches.
theme_affiliation_tex='\sffamily\small Axiom Foundation\par}'
author_affiliation_tex='^[[:space:]]*Axiom Foundation\\par\}$'
actual_text_tex='ActualText={Axiom Foundation}'
# The wordmark's alt text also reads "Axiom Foundation", so match the span.
affiliation_html='<span class="affiliation">Axiom Foundation</span>'

# The wordmark's hidden text must reach the PDF without changing what the
# page shows. Compile the kept .tex with and without it: pypdf must find the
# text only in the first, and page 1 must match to the pixel.
hidden_text_is_invisible() {
  local dir="$1" metric differing compare_status=0
  sed 's/\\axiomhiddentext{Axiom Foundation}//' "$dir/paper.tex" >"$dir/hidden-without.tex" || return 1
  cp "$dir/paper.tex" "$dir/hidden-with.tex" || return 1
  if cmp -s "$dir/hidden-with.tex" "$dir/hidden-without.tex"; then
    printf '# paper.tex has no hidden text to remove\n'
    return 1
  fi
  local job
  for job in hidden-with hidden-without; do
    (cd "$dir" && xelatex -interaction=nonstopmode -halt-on-error "$job.tex") >"$dir/$job.out" 2>&1 || return 1
    pdftoppm -f 1 -l 1 -r 96 -png -singlefile "$dir/$job.pdf" "$dir/$job" || return 1
  done
  pypdf_count "$dir/hidden-with.pdf" "Axiom Foundation" plain 1 || return 1
  pypdf_count "$dir/hidden-without.pdf" "Axiom Foundation" plain 0 || return 1
  metric="$(compare -metric AE "$dir/hidden-with.png" "$dir/hidden-without.png" null: 2>&1)" || compare_status=$?
  if ((compare_status > 1)); then
    printf '# compare failed: %s\n' "$metric"
    return 1
  fi
  read -r differing _ <<<"$metric"
  printf '# %s pixels differ\n' "$differing"
  [[ "$differing" == 0 ]]
}

# The wordmark's height in the compiled stylesheet that the page links.
wordmark_css_height() {
  local href rule
  href="$(grep -o 'href="[^"]*/bootstrap-[^"]*\.min\.css"' "$1/paper.html" | head -n 1)" || return 1
  href="${href#href=\"}"
  rule="$(grep -o '\.axiom-wordmark{[^}]*}' "$1/${href%\"}")" || return 1
  printf '# %s\n' "$rule"
  grep -qE -- "--axiom-wordmark-height: *$2;" <<<"$rule" &&
    grep -qE -- '[{;]height: *var\(--axiom-wordmark-height\)' <<<"$rule"
}

# The shipped example: wordmark by default, author affiliation kept.
mkdir -p "$project/example"
cp "$root/example/paper.qmd" "$project/example/"
if render example; then
  d="$project/example"
  check "example PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "example PDF gives the wordmark its text" has "$d/paper.tex" "$actual_text_tex"
  check "example PDF keeps the author affiliation" has_line "$d/paper.tex" "$author_affiliation_tex"
  check "example PDF exists" test -s "$d/paper.pdf"
  check "example HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "example HTML wordmark URL resolves to the kit SVG" cmp "$d/$wordmark_path.svg" "$assets/axiom-wordmark.svg"
  check "example HTML keeps the author affiliation" has "$d/paper.html" "$affiliation_html"
  check "example HTML keeps the affiliations block" has "$d/paper.html" 'class="axiom-affiliations"'
fi

case_document() {
  mkdir -p "$project/$1"
  cat >"$project/$1/paper.qmd"
}

# Without author affiliations, the wordmark replaces the stock theme's byline,
# the plain text "Axiom Foundation" (filters/wordmark-affiliation.lua).
case_document no-affiliation <<'QMD'
---
title: "No affiliation"
author: Ada Example
format:
  axiom-paper-pdf: default
  axiom-paper-html: default
---
Body.
QMD
if render no-affiliation; then
  d="$project/no-affiliation"
  check "no-affiliation PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "no-affiliation PDF sets the wordmark height and left trim" has_flat "$d/paper.tex" '\includegraphics[height=0.45in,trim=19.88bp 0 0 0,'
  check "no-affiliation PDF gives the wordmark its text" has "$d/paper.tex" "$actual_text_tex"
  check "no-affiliation PDF exposes the wordmark in extracted text" pdf_has_line "$d/paper.pdf" "Axiom Foundation"
  check "no-affiliation PDF omits the theme byline" lacks "$d/paper.tex" "$theme_affiliation_tex"
  for mode in "" -layout -raw; do
    check "no-affiliation PDF gives pdftotext${mode:+ $mode} one Axiom Foundation" pdftotext_count "$d/paper.pdf" "Axiom Foundation" "$mode" 1
  done
  for mode in plain layout; do
    check "no-affiliation PDF gives pypdf ($mode) one Axiom Foundation" pypdf_count "$d/paper.pdf" "Axiom Foundation" "$mode" 1
  done
  check "no-affiliation PDF hides the wordmark's text from view" hidden_text_is_invisible "$d"
  check "no-affiliation HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "no-affiliation HTML omits the theme byline" lacks "$d/paper.html" "$affiliation_html"
  check "no-affiliation HTML has no empty affiliations block" lacks "$d/paper.html" "axiom-affiliations"
  check "no-affiliation HTML sizes the wordmark 3rem high" wordmark_css_height "$d" 3rem
fi

# LuaLaTeX can add a second /Group to the embedded wordmark. A successful
# render alone does not catch the duplicate PDF key.
case_document lualatex <<'QMD'
---
title: "No affiliation"
author: Ada Example
format:
  axiom-paper-pdf:
    pdf-engine: lualatex
---
Body.
QMD
pdf_uses_luatex() { pdfinfo "$1" | grep -E '^Producer:[[:space:]]+LuaTeX' >/dev/null; }
if render lualatex; then
  d="$project/lualatex"
  check "lualatex PDF uses LuaTeX" pdf_uses_luatex "$d/paper.pdf"
  check "lualatex PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "lualatex PDF passes qpdf validation" qpdf --check "$d/paper.pdf"
fi

# An author affiliation prints beside the wordmark, whatever it names.
case_document other-institution <<'QMD'
---
title: "Other institution"
author:
  - name: Ada Example
    affiliations:
      - name: Example University
format:
  axiom-paper-pdf: default
  axiom-paper-html: default
---
Body.
QMD
if render other-institution; then
  d="$project/other-institution"
  check "other-institution PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "other-institution PDF prints the author affiliation" has_line "$d/paper.tex" '^[[:space:]]*Example University\\par\}$'
  check "other-institution HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "other-institution HTML prints the author affiliation" has "$d/paper.html" '<span class="affiliation">Example University</span>'
fi

# A theme for another institution keeps its byline beside the wordmark, and the
# wordmark keeps its own label: `wordmark-alt` is ignored. The document repeats
# the whole theme map, which works whether Quarto replaces the theme file's
# map with it (before 1.11) or merges the two (from 1.11).
{
  printf -- '---\ntitle: "Custom theme"\nauthor: Ada Example\n'
  sed 's/^  affiliation: .*/  affiliation: Example Institute/' "$root/_extensions/axiom/theme-axiom.yml"
  printf '  wordmark-alt: Example Institute\n'
  printf 'format:\n  axiom-paper-pdf: default\n  axiom-paper-html: default\n---\nBody.\n'
} | case_document custom-theme
if render custom-theme; then
  d="$project/custom-theme"
  check "custom-theme fixture names another institution" has "$d/paper.qmd" "affiliation: Example Institute"
  check "custom-theme fixture labels the wordmark for it" has "$d/paper.qmd" "wordmark-alt: Example Institute"
  check "custom-theme PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "custom-theme PDF keeps the wordmark's text" has "$d/paper.tex" "$actual_text_tex"
  check "custom-theme PDF keeps the wordmark's alt text" has_flat "$d/paper.tex" 'alt={Axiom Foundation}]'
  check "custom-theme PDF text has the wordmark" pdf_has_line "$d/paper.pdf" "Axiom Foundation"
  check "custom-theme PDF prints the theme byline" has "$d/paper.tex" '\sffamily\small Example Institute\par}'
  check "custom-theme PDF text has the theme byline" pdf_has_line "$d/paper.pdf" "Example Institute"
  check "custom-theme HTML includes the wordmark with its alt text" has "$d/paper.html" "$wordmark_html"
  check "custom-theme HTML prints the theme byline" has "$d/paper.html" '<span class="affiliation">Example Institute</span>'
fi

# A theme map written for version 1.0.0 of this extension, as main shipped
# it: `wordmark:` and no `wordmark-alt`. Its affiliation is the plain text
# "Axiom Foundation", so the wordmark replaces its byline. Replacing or merging
# the theme file's map gives the same result.
case_document legacy-theme <<'QMD'
---
title: "Legacy theme"
author: Ada Example
axiom-theme:
  name: axiom
  accent-css: "#d97706"
  accent-tex: D97706
  accent-hover-css: "#b45309"
  accent-hover-tex: B45309
  affiliation: Axiom Foundation
  wordmark: assets/axiom-wordmark.svg
format:
  axiom-paper-pdf: default
  axiom-paper-html: default
---
Body.
QMD
if render legacy-theme; then
  d="$project/legacy-theme"
  check "legacy-theme fixture is the 1.0.0 map" has "$d/paper.qmd" "  wordmark: assets/axiom-wordmark.svg"
  check "legacy-theme fixture has no wordmark-alt" lacks "$d/paper.qmd" "wordmark-alt"
  check "legacy-theme PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "legacy-theme PDF gives the wordmark its text" has "$d/paper.tex" "$actual_text_tex"
  check "legacy-theme PDF gives the wordmark alt text" has_flat "$d/paper.tex" 'alt={Axiom Foundation}]'
  check "legacy-theme PDF omits the theme byline" lacks "$d/paper.tex" "$theme_affiliation_tex"
  check "legacy-theme PDF text has the wordmark only" pdf_line_count "$d/paper.pdf" "Axiom Foundation" 1
  check "legacy-theme HTML includes the wordmark with its alt text" has "$d/paper.html" "$wordmark_html"
  check "legacy-theme HTML omits the theme byline" lacks "$d/paper.html" "$affiliation_html"
fi

# The same 1.0.0 map naming another institution keeps its byline, and the
# wordmark keeps "Axiom Foundation" as its text.
case_document legacy-other <<'QMD'
---
title: "Legacy theme, other institution"
author: Ada Example
axiom-theme:
  name: axiom
  accent-css: "#d97706"
  accent-tex: D97706
  accent-hover-css: "#b45309"
  accent-hover-tex: B45309
  affiliation: Example Institute
  wordmark: assets/axiom-wordmark.svg
format:
  axiom-paper-pdf: default
  axiom-paper-html: default
---
Body.
QMD
if render legacy-other; then
  d="$project/legacy-other"
  check "legacy-other fixture is the 1.0.0 map" has "$d/paper.qmd" "  wordmark: assets/axiom-wordmark.svg"
  check "legacy-other PDF gives the wordmark its text" has "$d/paper.tex" "$actual_text_tex"
  check "legacy-other PDF gives the wordmark alt text" has_flat "$d/paper.tex" 'alt={Axiom Foundation}]'
  check "legacy-other PDF prints the theme byline" has "$d/paper.tex" '\sffamily\small Example Institute\par}'
  check "legacy-other PDF text has the theme byline" pdf_has_line "$d/paper.pdf" "Example Institute"
  check "legacy-other HTML includes the wordmark with its alt text" has "$d/paper.html" "$wordmark_html"
  check "legacy-other HTML prints the theme byline" has "$d/paper.html" '<span class="affiliation">Example Institute</span>'
fi

# Markup in a map's `wordmark-alt` never reaches the wordmark's label.
case_document legacy-markup <<'QMD'
---
title: "Legacy theme, formatted label"
author: Ada Example
axiom-theme:
  name: axiom
  accent-css: "#d97706"
  accent-tex: D97706
  accent-hover-css: "#b45309"
  accent-hover-tex: B45309
  affiliation: Axiom Foundation
  wordmark: assets/axiom-wordmark.svg
  wordmark-alt: "*Axiom* Foundation"
format:
  axiom-paper-pdf: default
  axiom-paper-html: default
---
Body.
QMD
if render legacy-markup; then
  d="$project/legacy-markup"
  check "legacy-markup fixture formats wordmark-alt" has "$d/paper.qmd" 'wordmark-alt: "*Axiom* Foundation"'
  check "legacy-markup PDF gives the wordmark plain text" has "$d/paper.tex" "$actual_text_tex"
  check "legacy-markup PDF gives the wordmark plain alt text" has_flat "$d/paper.tex" 'alt={Axiom Foundation}]'
  check "legacy-markup PDF has no formatted label" lacks "$d/paper.tex" '\emph{Axiom}'
  check "legacy-markup HTML gives the wordmark plain alt text" has "$d/paper.html" "$wordmark_html"
  check "legacy-markup HTML has no formatted label" lacks "$d/paper.html" '<em>Axiom</em>'
fi

# A linked affiliation is not the plain text "Axiom Foundation", so its byline
# prints beside the wordmark with the link kept.
{
  printf -- '---\ntitle: "Linked affiliation"\nauthor: Ada Example\n'
  sed 's|^  affiliation: .*|  affiliation: "[Axiom Foundation](https://example.invalid/)"|' "$root/_extensions/axiom/theme-axiom.yml"
  printf 'format:\n  axiom-paper-pdf: default\n  axiom-paper-html: default\n---\nBody.\n'
} | case_document linked-affiliation
if render linked-affiliation; then
  d="$project/linked-affiliation"
  check "linked-affiliation fixture links the affiliation" has "$d/paper.qmd" '(https://example.invalid/)"'
  check "linked-affiliation PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "linked-affiliation PDF prints the linked byline" has_flat "$d/paper.tex" '\href{https://example.invalid/}{Axiom Foundation}'
  check "linked-affiliation PDF keeps the link" pdf_has_url "$d/paper.pdf" "https://example.invalid/"
  check "linked-affiliation PDF text has the wordmark and the byline" pdf_line_count "$d/paper.pdf" "Axiom Foundation" 2
  check "linked-affiliation HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "linked-affiliation HTML prints the linked byline" has "$d/paper.html" '<span class="affiliation"><a href="https://example.invalid/">Axiom Foundation</a></span>'
fi

# Other formatting is not plain text either, so the partials print its byline
# as written.
{
  printf -- '---\ntitle: "Formatted affiliation"\nauthor: Ada Example\n'
  sed 's|^  affiliation: .*|  affiliation: "**Axiom Foundation**"|' "$root/_extensions/axiom/theme-axiom.yml"
  printf 'format:\n  axiom-paper-pdf: default\n  axiom-paper-html: default\n---\nBody.\n'
} | case_document formatted-affiliation
if render formatted-affiliation; then
  d="$project/formatted-affiliation"
  check "formatted-affiliation fixture formats the affiliation" has "$d/paper.qmd" 'affiliation: "**Axiom Foundation**"'
  check "formatted-affiliation PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "formatted-affiliation PDF prints the formatted byline" has_flat "$d/paper.tex" '\sffamily\small \textbf{Axiom Foundation}\par}'
  check "formatted-affiliation PDF text has the wordmark and the byline" pdf_line_count "$d/paper.pdf" "Axiom Foundation" 2
  check "formatted-affiliation HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "formatted-affiliation HTML prints the formatted byline" has "$d/paper.html" '<span class="affiliation"><strong>Axiom Foundation</strong></span>'
fi

# An axiom-theme variable under a format outranks the metadata, so the filter
# leaves the flag unset and the partials print that theme's byline beside the
# wordmark, though the metadata still names "Axiom Foundation".
{
  printf -- '---\ntitle: "Variable theme"\nauthor: Ada Example\nformat:\n'
  for format in axiom-paper-pdf axiom-paper-html; do
    printf '  %s:\n    variables:\n' "$format"
    sed -e 's/^  affiliation: .*/  affiliation: Example Institute/' -e 's/^/      /' "$root/_extensions/axiom/theme-axiom.yml"
  done
  printf -- '---\nBody.\n'
} | case_document variable-theme
if render variable-theme; then
  d="$project/variable-theme"
  check "variable-theme fixture sets the theme under variables" has "$d/paper.qmd" "        affiliation: Example Institute"
  check "variable-theme PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "variable-theme PDF prints the variable's byline" has "$d/paper.tex" '\sffamily\small Example Institute\par}'
  check "variable-theme HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "variable-theme HTML prints the variable's byline" has "$d/paper.html" '<span class="affiliation">Example Institute</span>'
fi

# Quarto runs the filter after it resolves shortcodes, so the filter treats an
# affiliation that a shortcode fills with "Axiom Foundation" as the wordmark's
# text.
{
  printf -- '---\ntitle: "Shortcode affiliation"\nauthor: Ada Example\ninstitution: Axiom Foundation\n'
  sed 's/^  affiliation: .*/  affiliation: "{{< meta institution >}}"/' "$root/_extensions/axiom/theme-axiom.yml"
  printf 'format:\n  axiom-paper-pdf: default\n  axiom-paper-html: default\n---\nBody.\n'
} | case_document shortcode-affiliation
if render shortcode-affiliation; then
  d="$project/shortcode-affiliation"
  check "shortcode-affiliation fixture uses a shortcode" has "$d/paper.qmd" 'affiliation: "{{< meta institution >}}"'
  check "shortcode-affiliation PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "shortcode-affiliation PDF omits the theme byline" lacks "$d/paper.tex" "$theme_affiliation_tex"
  # A theme byline opens with this; the hidden text's group has no space.
  check "shortcode-affiliation PDF prints no theme byline" lacks "$d/paper.tex" '{\sffamily\small '
  check "shortcode-affiliation PDF text has the wordmark only" pdf_line_count "$d/paper.pdf" "Axiom Foundation" 1
  check "shortcode-affiliation HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "shortcode-affiliation HTML omits the theme byline" lacks "$d/paper.html" "$affiliation_html"
  check "shortcode-affiliation HTML has no affiliations block" lacks "$d/paper.html" "axiom-affiliations"
fi

# Only the exact text "Axiom Foundation" counts: a longer name and a different
# case both print beside the wordmark.
for spec in "near-miss:Axiom Foundation Europe" "lowercase-affiliation:axiom foundation"; do
  name="${spec%%:*}"
  text="${spec#*:}"
  {
    printf -- '---\ntitle: "Near miss"\nauthor: Ada Example\n'
    sed "s|^  affiliation: .*|  affiliation: $text|" "$root/_extensions/axiom/theme-axiom.yml"
    printf 'format:\n  axiom-paper-pdf: default\n  axiom-paper-html: default\n---\nBody.\n'
  } | case_document "$name"
  if render "$name"; then
    d="$project/$name"
    check "$name fixture sets the affiliation" has "$d/paper.qmd" "  affiliation: $text"
    check "$name PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
    check "$name PDF prints the theme byline" has "$d/paper.tex" "\\sffamily\\small $text\\par}"
    check "$name PDF text has the theme byline" pdf_has_line "$d/paper.pdf" "$text"
    check "$name HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
    check "$name HTML prints the theme byline" has "$d/paper.html" "<span class=\"affiliation\">$text</span>"
  fi
done

# The filter clears a flag that a document sets in metadata, and the partials
# read the flag only while the wordmark shows. With the wordmark off, a flag
# set in metadata or as a Pandoc variable leaves the byline in place.
case_document hand-flag <<'QMD'
---
title: "Hand-set flag"
author: Ada Example
wordmark: false
axiom-wordmark-shows-affiliation: true
format:
  axiom-paper-pdf: default
  axiom-paper-html: default
---
Body.
QMD
if render hand-flag; then
  d="$project/hand-flag"
  check "hand-flag PDF omits the wordmark" lacks "$d/paper.tex" "axiom-wordmark"
  check "hand-flag PDF prints the theme byline" has "$d/paper.tex" "$theme_affiliation_tex"
  check "hand-flag HTML omits the wordmark" lacks "$d/paper.html" "axiom-wordmark"
  check "hand-flag HTML prints the theme byline" has "$d/paper.html" "$affiliation_html"
fi

case_document hand-flag-variable <<'QMD'
---
title: "Hand-set flag variable"
author: Ada Example
wordmark: false
format:
  axiom-paper-pdf:
    variables:
      axiom-wordmark-shows-affiliation: true
  axiom-paper-html:
    variables:
      axiom-wordmark-shows-affiliation: true
---
Body.
QMD
if render hand-flag-variable; then
  d="$project/hand-flag-variable"
  check "hand-flag-variable PDF omits the wordmark" lacks "$d/paper.tex" "axiom-wordmark"
  check "hand-flag-variable PDF prints the theme byline" has "$d/paper.tex" "$theme_affiliation_tex"
  check "hand-flag-variable HTML omits the wordmark" lacks "$d/paper.html" "axiom-wordmark"
  check "hand-flag-variable HTML prints the theme byline" has "$d/paper.html" "$affiliation_html"
fi

# With the wordmark on, a flag set in metadata does not hide another
# institution's byline.
{
  printf -- '---\ntitle: "Hand-set flag, wordmark on"\nauthor: Ada Example\n'
  printf 'axiom-wordmark-shows-affiliation: true\n'
  sed 's/^  affiliation: .*/  affiliation: Example Institute/' "$root/_extensions/axiom/theme-axiom.yml"
  printf 'format:\n  axiom-paper-pdf: default\n  axiom-paper-html: default\n---\nBody.\n'
} | case_document hand-flag-shown
if render hand-flag-shown; then
  d="$project/hand-flag-shown"
  check "hand-flag-shown fixture sets the flag" has "$d/paper.qmd" "axiom-wordmark-shows-affiliation: true"
  check "hand-flag-shown PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "hand-flag-shown PDF prints the theme byline" has "$d/paper.tex" '\sffamily\small Example Institute\par}'
  check "hand-flag-shown HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "hand-flag-shown HTML prints the theme byline" has "$d/paper.html" '<span class="affiliation">Example Institute</span>'
fi

# `wordmark: false` removes it from both formats and restores the byline.
case_document opt-out <<'QMD'
---
title: "Opt out"
author: Ada Example
wordmark: false
format:
  axiom-paper-pdf: default
  axiom-paper-html: default
---
Body.
QMD
# A render must leave the author's existing files with these basenames intact.
printf 'Document asset\n' >"$project/opt-out/axiom-wordmark.pdf"
printf '<svg xmlns="http://www.w3.org/2000/svg"><title>Document asset</title></svg>\n' >"$project/opt-out/axiom-wordmark.svg"
if render opt-out; then
  d="$project/opt-out"
  check "opt-out PDF omits the wordmark" lacks "$d/paper.tex" "axiom-wordmark"
  check "opt-out PDF omits accsupp" lacks "$d/paper.tex" "accsupp"
  check "opt-out PDF omits the hidden text macro" lacks "$d/paper.tex" '\axiomhiddentext'
  check "opt-out PDF prints the theme byline" has "$d/paper.tex" "$theme_affiliation_tex"
  check "opt-out HTML omits the wordmark" lacks "$d/paper.html" "axiom-wordmark"
  check "opt-out HTML prints the theme byline" has "$d/paper.html" "$affiliation_html"
  check "opt-out PDF preserves a same-named local asset" has "$d/axiom-wordmark.pdf" "Document asset"
  check "opt-out HTML preserves a same-named local asset" has "$d/axiom-wordmark.svg" "Document asset"
fi

# A format-level `wordmark: false` affects only that format.
case_document pdf-opt-out <<'QMD'
---
title: "PDF opt out"
author: Ada Example
format:
  axiom-paper-pdf:
    wordmark: false
  axiom-paper-html: default
---
Body.
QMD
if render pdf-opt-out; then
  d="$project/pdf-opt-out"
  check "pdf-opt-out PDF omits the wordmark" lacks "$d/paper.tex" "axiom-wordmark"
  check "pdf-opt-out PDF omits accsupp" lacks "$d/paper.tex" "accsupp"
  check "pdf-opt-out PDF omits the hidden text macro" lacks "$d/paper.tex" '\axiomhiddentext'
  check "pdf-opt-out PDF prints the theme byline" has "$d/paper.tex" "$theme_affiliation_tex"
  check "pdf-opt-out HTML includes the wordmark" has "$d/paper.html" "$wordmark_html"
  check "pdf-opt-out HTML omits the theme byline" lacks "$d/paper.html" "$affiliation_html"
fi

case_document html-opt-out <<'QMD'
---
title: "HTML opt out"
author: Ada Example
format:
  axiom-paper-pdf: default
  axiom-paper-html:
    wordmark: false
---
Body.
QMD
if render html-opt-out; then
  d="$project/html-opt-out"
  check "html-opt-out PDF includes the wordmark" has "$d/paper.tex" "$wordmark_tex"
  check "html-opt-out PDF omits the theme byline" lacks "$d/paper.tex" "$theme_affiliation_tex"
  check "html-opt-out HTML omits the wordmark" lacks "$d/paper.html" "axiom-wordmark"
  check "html-opt-out HTML prints the theme byline" has "$d/paper.html" "$affiliation_html"
fi

# Self-contained HTML embeds the SVG instead of linking it.
case_document embedded <<'QMD'
---
title: "Embedded"
author: Ada Example
format:
  axiom-paper-html:
    embed-resources: true
---
Body.
QMD
if render embedded; then
  d="$project/embedded"
  check "embedded HTML inlines the wordmark" has "$d/paper.html" 'class="axiom-wordmark" src="data:image/svg+xml;base64,'
  check "embedded HTML does not link the wordmark file" lacks "$d/paper.html" "src=\"$wordmark_path.svg\""
fi

# The base extension's HTML format shares the partials. Its PDF format is not
# rendered here: it already fails on main, because Quarto resolves its
# axiom-font-dir to an extension path (#3).
case_document base-html <<'QMD'
---
title: "Base HTML"
author: Ada Example
format:
  axiom-html: default
---
Body.
QMD
if render base-html; then
  check "base-html includes the wordmark" has "$project/base-html/paper.html" "$wordmark_html"
  # The base extension needs its own filter entry to skip the byline.
  check "base-html omits the theme byline" lacks "$project/base-html/paper.html" "axiom-affiliations"
fi

# Quarto publishes the SVG with the site. A document sharing the asset's
# basename must still render and contain the paper's PDF content.
site="$work/site"
mkdir -p "$site/papers"
cp -R "$root/_extensions" "$site/"
printf 'project:\n  type: website\n  output-dir: _site\n' >"$site/_quarto.yml"
printf -- '---\ntitle: Home\n---\n' >"$site/index.qmd"
cat >"$site/papers/axiom-wordmark.qmd" <<'QMD'
---
title: In a website
format:
  axiom-paper-pdf: default
  axiom-paper-html: default
---
Body.
QMD
if (cd "$site" && quarto render) >"$work/site.log" 2>&1; then
  ok "website renders"
  page="$site/_site/papers/axiom-wordmark"
  svg='../site_libs/quarto-contrib/quarto-project/axiom/assets/axiom-wordmark.svg'
  check "website output includes the wordmark" has "$page.html" "<img class=\"axiom-wordmark\" src=\"$svg\" alt=\"Axiom Foundation\">"
  check "website output copies the wordmark file" cmp "$site/_site/papers/$svg" "$assets/axiom-wordmark.svg"
  check "a paper named axiom-wordmark renders its own PDF" pdf_has_line "$page.pdf" "In a website"
else
  not_ok "website renders"
  sed 's/^/    /' "$work/site.log"
fi

if ((failures > 0)); then
  printf '%d check(s) failed\n' "$failures"
  exit 1
fi
echo "All checks passed"
