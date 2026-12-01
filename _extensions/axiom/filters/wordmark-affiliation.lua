-- The title block prints the theme's affiliation as a byline when no author
-- lists one. The wordmark's label is always "Axiom Foundation", so while the
-- wordmark shows, a byline with that text would repeat it. Pandoc templates
-- cannot compare strings, so this filter sets axiom-wordmark-shows-affiliation
-- when the theme's affiliation is the plain text "Axiom Foundation". It runs
-- after Quarto's own filters (`at: post-quarto` in each _extension.yml), so it
-- compares the text that shortcodes produce. Any other affiliation prints, and
-- so does one with a link or other markup. The partials decide whether the
-- wordmark shows, and read the flag only while it does.
--
-- A format's `variables:` (or `-V`) can set an axiom-theme value, and the
-- template then reads it instead of the metadata. The filter does not compare
-- that value: whenever one is set, it leaves the flag unset, so the byline the
-- variable names prints, even "Axiom Foundation".
--
-- The filter owns the flag in metadata: it clears any value a document sets
-- there. A Pandoc variable of the same name (a format's `variables:` or `-V`)
-- outranks metadata, and a filter can read it but not clear it. Set to true,
-- it hides any theme byline while the wordmark shows; set to false, it prints
-- the "Axiom Foundation" byline beside the wordmark. The partials ignore the
-- flag while the wordmark is off, so no hand-set value hides the byline then.
--
-- Adapted from PolicyEngine/policyengine-quarto#2 at acc13cc, which compares
-- the affiliation with the theme's wordmark-alt. Axiom's formats choose the
-- wordmark image, so its partials write the label and no theme key feeds it.
local flag = "axiom-wordmark-shows-affiliation"
-- The label both partials give the wordmark.
local wordmark_label = "Axiom Foundation"

-- The text of a value with no markup: a string, or inlines that are only
-- words and spaces. Anything else returns nil.
local function plain_text(value)
  local kind = pandoc.utils.type(value)
  if kind == "string" then
    return value
  end
  if kind ~= "Inlines" then
    return nil
  end
  for _, inline in ipairs(value) do
    if inline.t ~= "Str" and inline.t ~= "Space" then
      return nil
    end
  end
  return pandoc.utils.stringify(value)
end

local function affiliation_is_label(meta)
  local theme = meta["axiom-theme"]
  if pandoc.utils.type(theme) ~= "table" then
    return false
  end
  return plain_text(theme.affiliation) == wordmark_label
end

-- False when a Pandoc variable supplies the axiom-theme value the template
-- reads.
local function theme_from_metadata()
  local variables = PANDOC_WRITER_OPTIONS and PANDOC_WRITER_OPTIONS.variables
  return variables == nil or variables["axiom-theme"] == nil
end

function Meta(meta)
  if theme_from_metadata() and affiliation_is_label(meta) then
    meta[flag] = true
  else
    meta[flag] = nil
  end
  return meta
end
