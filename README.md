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
  affiliation, the title block prints the theme's `affiliation` as a byline,
  "Axiom Foundation" in the shipped theme. While the wordmark shows, it
  replaces that byline only when the affiliation is exactly the plain text
  "Axiom Foundation". Any other affiliation prints beside the wordmark, and so
  does one with a link or other formatting. Author affiliations print by name
  only: one given only as a department prints as an empty entry in both
  formats (beside another affiliation, a lone separator shows), so the
  department never appears.
- `kicker`: short register line above the title; defaults to `WORKING PAPER`.
- `revision`: revision number shown with the ISO document date.
- `status`: Markdown body for the status banner; the format supplies its label.
- `theme`: Axiom is the sole v1 theme and is already selected. Leave Quarto's
  HTML `theme` override unset; shared values live in `theme-axiom.yml` so a
  future format can point the same partials at one new theme file. A
  document can set its own `axiom-theme`. Before Quarto 1.11 that map
  replaces the theme file's map, so a key it leaves out is unset: without
  `accent-tex` or `accent-hover-tex` the PDF does not build, without
  `accent-css` or `accent-hover-css` the HTML loses its accent colours, and
  without `affiliation` no byline prints. From Quarto 1.11 the two maps
  merge, and missing keys come from the theme file. The wordmark's text does
  not come from the theme, so a `wordmark-alt` key is ignored.

See `example/paper.qmd` for a minimal two-format paper.

PDF rendering copies `fonts/` beside the source document. Add that copy to
`.gitignore`. The PDF includes the vector wordmark directly from the extension.
HTML links to the extension's SVG. When publishing a Quarto project with an
output directory, publish the whole output directory so the SVG goes with the
page. Set `embed-resources: true` for a standalone HTML file.

## Development

`scripts/check.sh` validates the SVG assets, confirms the committed PDF
wordmark still matches the SVG, and renders test documents in every paper
format with and without the wordmark. It needs Quarto, XeLaTeX, xmllint,
rsvg-convert, Poppler tools and ImageMagick. CI runs it on every pull request.

`_extensions/axiom/assets/axiom-wordmark.svg` is the full lockup from the
[Axiom brand kit](https://github.com/TheAxiomFoundation/axiom-brand),
`svg/wordmark/full/axiom-full-w350-gradient.svg`, copied unchanged. Replace
it with a newer kit file rather than editing it. The PDF wordmark is a vector
conversion of that SVG, committed so rendering needs no conversion step.
After changing the SVG, run `scripts/build-wordmark-pdf.sh` and commit both
files, update the kit blob id in `scripts/check.sh`, and re-measure the left
padding that `partials/title.tex` trims and `axiom.scss` offsets so the first
glyph stays flush with the kicker.
