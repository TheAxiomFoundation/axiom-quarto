-- The title block prints the theme's affiliation as a byline when no author
-- lists one. The wordmark's label is always "Axiom Foundation", so while the
-- wordmark shows, a byline with that text would repeat it. Pandoc templates
-- cannot compare strings, so this filter sets axiom-wordmark-shows-affiliation
-- for the partials. It sets the flag only while the wordmark shows and the
-- theme's affiliation is the plain text "Axiom Foundation". Any other
-- affiliation prints, and so does one with a link or other markup.
--
-- The filter owns the flag: it clears any value a document sets, so a byline
-- cannot be hidden by hand.
--
-- Adapted from PolicyEngine/policyengine-quarto#2 at acc13cc, which compares
-- the affiliation with the theme's wordmark-alt. Axiom's formats choose the
-- wordmark image, so its partials write the label and no theme key feeds it.
local flag = "axiom-wordmark-shows-affiliation"
-- The label both partials give the wordmark.
local wordmark_label = "Axiom Foundation"

local function shown(wordmark)
  if wordmark == nil or wordmark == false then
    return false
  end
  return pandoc.utils.stringify(wordmark) ~= ""
end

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

local function wordmark_shows_affiliation(meta)
  if not shown(meta.wordmark) then
    return false
  end
  local theme = meta["axiom-theme"]
  if pandoc.utils.type(theme) ~= "table" then
    return false
  end
  return plain_text(theme.affiliation) == wordmark_label
end

function Meta(meta)
  if wordmark_shows_affiliation(meta) then
    meta[flag] = true
  else
    meta[flag] = nil
  end
  return meta
end
