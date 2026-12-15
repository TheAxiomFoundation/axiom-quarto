# axiom-quarto

Quarto formats for Axiom working papers, with local static fonts for hermetic
PDF and HTML rendering.

```sh
quarto add TheAxiomFoundation/axiom-quarto
```

Use `axiom-paper-pdf` and `axiom-paper-html` in the document `format` block.

Metadata:

- `wordmark`: the Axiom Foundation wordmark heads the PDF and HTML title
  blocks; defaults to `true`. Set `wordmark: false` to omit it from a
  document, or set it under one format to omit it there only. Its text
  alternative is always "Axiom Foundation". When no author lists an
  affiliation, the extension prints the theme's `affiliation` as a byline,
  "Axiom Foundation" in the shipped theme. While the wordmark shows, the
  extension omits that byline only when the affiliation is exactly the plain
  text "Axiom Foundation" once Quarto resolves shortcodes. The extension
  prints any other affiliation beside the wordmark, including one with a link
  or other formatting. A Pandoc variable for the extension's internal flag,
  `axiom-wordmark-shows-affiliation`, takes precedence over that rule. While
  the wordmark shows, the extension omits any theme byline when that variable
  is YAML `true` or any non-empty text, "false" included, whether it comes
  from a format's `variables:` or from `-V`. It prints the byline, even "Axiom
  Foundation", when the variable is YAML `false` or empty. The extension
  prints author affiliations by name only. When an author's affiliation has
  only a department, the extension prints an empty entry in HTML and nothing
  in the PDF; beside another affiliation, it prints a lone separator in both
  formats ([#4](https://github.com/TheAxiomFoundation/axiom-quarto/issues/4)).
- `kicker`: short register line above the title; defaults to `WORKING PAPER`.
- `revision`: revision number shown with the ISO document date.
- `status`: Markdown body for the status banner; the format supplies its label.
- `theme`: Axiom is the sole v1 theme, and the extension already selects it.
  Leave Quarto's HTML `theme` override unset; shared values live in
  `theme-axiom.yml` so a future format can point the same partials at one new
  theme file. An author can set `axiom-theme` in a document's front matter.
  Before 1.11, Quarto replaces the theme file's map with the document's, so a
  key missing from the document's map has no value. Without `accent-tex` or
  `accent-hover-tex` the PDF does not build. In HTML, each missing key
  (`accent-css` or `accent-hover-css`) leaves only its corresponding colour
  unset. Without `affiliation` the extension prints no byline. Quarto 1.11 and
  later merge the two maps for a document in a subfolder of a Quarto project,
  and missing keys come from the theme file. At the project root or outside
  any project, Quarto 1.11 still replaces the theme file's map. With only
  `axiom-theme.affiliation`, the HTML loses both accent colours and the PDF
  does not build. An `axiom-theme` map under a format's `variables:` outranks
  both metadata maps. On the command line, use `--variable-json` if your
  Pandoc supports it. Quarto 1.7.34 bundles Pandoc 3.6.3, which lacks that
  option. `-V` passes plain text and cannot supply a map. The extension prints
  the variable's byline beside the wordmark, even "Axiom Foundation", except
  under the flag settings above. The extension ignores any `wordmark-alt` key,
  since the wordmark's text does not come from the theme.

See `example/paper.qmd` for a minimal two-format paper.

PDF rendering copies `fonts/` beside the source document. Add that copy to
`.gitignore`. The PDF includes the vector wordmark directly from the extension,
and while the wordmark shows, the PDF build needs the TeX packages graphicx
and accsupp. Quarto builds the formats' PDFs with XeLaTeX. With a
`pdf-engine` that does not run XeTeX, such as `lualatex`, text extractors find
no "Axiom Foundation" in a title block where the extension omits the byline
for the wordmark.
HTML links to the extension's SVG. When publishing a Quarto project with an
output directory, publish the whole output directory so the SVG goes with the
page. Set `embed-resources: true` for a standalone HTML file.

## Development

`scripts/check.sh` validates the SVG assets, confirms the committed PDF
wordmark still matches the SVG, and renders test documents in every paper
format with and without the wordmark. It needs Git, Quarto, XeLaTeX and
LuaLaTeX with the graphicx and accsupp packages, qpdf, xmllint, rsvg-convert,
Poppler tools, ImageMagick, and Python 3 with pypdf. CI runs it on every pull
request.

`_extensions/axiom/assets/axiom-wordmark.svg` is the full lockup from the
[Axiom brand kit](https://github.com/TheAxiomFoundation/axiom-brand),
`svg/wordmark/full/axiom-full-w350-gradient.svg`, copied unchanged. Replace
it with a newer kit file rather than editing it. The PDF wordmark is a vector
conversion of that SVG, committed so rendering needs no conversion step.
After changing the SVG, run `scripts/build-wordmark-pdf.sh` and commit both
files, update the kit blob id in `scripts/check.sh`, and re-measure the left
padding that `partials/title.tex` trims and `axiom.scss` offsets so the first
glyph stays flush with the kicker.
