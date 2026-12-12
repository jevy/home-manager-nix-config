# art-wallpaper: pick a random public-domain painting and stage it for the
# quickshell wallpaper. Two sources:
#
#   famous     ($ART_WALLPAPER_FAMOUS_PCT percent of picks, default 100):
#              paintings with an article in 10+ Wikipedias whose artist died
#              before 1930, image on Wikimedia Commons. The list lives in
#              famous.json, rebuilt by `art-wallpaper refresh` and whenever
#              it is over 30 days old: QLever's Wikidata endpoint answers the
#              query in ~2 s (query.wikidata.org timed out at 60 s, 2026-12),
#              then Commons gives image sizes, 50 files a call. ~1250
#              paintings, ~275 landscape and big enough. Their text is the
#              English Wikipedia article's intro.
#   Cleveland  the Cleveland Museum of Art open-access API; also the
#              fallback when the famous list is used up or can't be fetched.
#
# No nudes (the screen is in view of the family): the Wikidata query drops
# anything tagged nude/nudity as genre or depicts, $nude_re drops titles
# from both sources, and with the OpenRouter key a vision check of the
# small image rejects the rest before it is shown (logged in skipped.jsonl).
# If that check can't run, the painting is passed over, not risked.
#
# Writes into $XDG_CACHE_HOME/art-wallpaper:
#   <id>.jpg       the painting (~3400-3840px long edge); id is the CMA
#                  number or the Wikidata Q-id
#   <id>.full.jpg  the full-resolution scan (up to 16384px), converted
#                  because quickshell's Qt has no TIFF reader; quickshell
#                  loads it only while you zoom in
#   current.json   {id,source,title,artist,date,size,url,image,webImage,
#                  fullImage,description,did_you_know,technique,tombstone,
#                  file[,guide,guideModel][,full]}; quickshell watches this
#                  file, so it is renamed into place, once with the small
#                  image and again as each of `guide` and `full` arrives
#   history.jsonl  one line per painting shown, to find one you liked again
#   skipped.jsonl  paintings the nudity check rejected; never picked again
#   famous.json    the famous-painting list
#
# Why Cleveland: the Art Institute of Chicago's image server sits behind a
# Cloudflare bot challenge (403 to curl, 2026-10), and the Met's API does not
# list image dimensions, so it can't filter for screen-shaped paintings
# without downloading each one. CMA lists width/height in the search result.
#
# `art-wallpaper pin [--new] [FILE]` writes the current painting (or, with
# --new, a fresh random one) plus its hash to FILE, by default the repo's
# pkgs/art-wallpaper/pinned.json, for the art-pinned strategy to fetchurl.
#
# Guide: an OpenRouter model ($model, ~$0.0005 and ~6 s per painting) gets
# the record plus a 900px copy of the image and returns a structured guide
# (hook, 3 why-it-matters points, 3 details to find by zooming, a longer
# "deeper" write-up) for the quickshell caption bubble. Laid out for quick
# scanning: short, fixed shape, no repeats of the source text. The image is
# sent inline, not as a URL: Wikimedia may refuse the provider's fetcher.
# The key file is baked in by default.nix from sops; without it, paintings
# just have the source text and no nudity check.

cache="${XDG_CACHE_HOME:-$HOME/.cache}/art-wallpaper"
api="https://openaccess-api.clevelandart.org/api/artworks/"
filter="type=Painting&has_image=1&cc0=1"
ua="art-wallpaper (personal desktop wallpaper)"
keyfile="${ART_WALLPAPER_KEY_FILE:-@keyfile@}"
model="${ART_WALLPAPER_MODEL:-z-ai/glm-5.3-flash}"
famous_pct="${ART_WALLPAPER_FAMOUS_PCT:-100}"
qlever="https://qlever.dev/api/wikidata"
commons="https://commons.wikimedia.org/w/api.php"

# Titles that usually mean a nude, checked before any download. Word
# boundaries so "Evening" and "Dianthus" pass.
nude_re='\b(nudes?|naked|venus|dana[eë]|olympia|bathers?|bathing|odalisques?|leda|susanna|bathsheba|andromeda|nymphs?|three graces|judge?ment of paris|diana|eve|toilet|toilette|reclining|origine du monde|maja desnuda)\b'

fetch() { curl -fsS --retry 3 --retry-all-errors -A "$ua" "$@"; }

# Scratch space for one run. A per-function `trap ... RETURN` doesn't work:
# it fires as soon as any inner function (fetch) returns.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

next() {
  mkdir -p "$cache"
  # Either file may be missing; cat still prints the other.
  seen=$(cat "$cache/history.jsonl" "$cache/skipped.jsonl" 2>/dev/null | jq -sc 'map(.id)' || true)
  [ -n "$seen" ] || seen='[]'

  pick=""
  for _ in 1 2 3 4 5 6 7 8; do
    pick=""
    if [ $((RANDOM % 100)) -lt "$famous_pct" ]; then
      pick=$(pick_famous) || pick=""
    fi
    [ -n "$pick" ] || pick=$(pick_cleveland) || pick=""
    [ -n "$pick" ] || break
    rc=0
    looks_nude "$pick" || rc=$?
    case $rc in
      1) break ;;
      0)
        echo "art-wallpaper: skipping $(jq -r '"\(.id) \(.title)"' <<<"$pick"): nudity" >&2
        jq -c --arg at "$(date -Iseconds)" '{id, title, artist, source, skipped: "nudity", at: $at}' <<<"$pick" >>"$cache/skipped.jsonl"
        ;;
      *) echo "art-wallpaper: nudity check failed for $(jq -r '.id' <<<"$pick"), passing it over" >&2 ;;
    esac
    seen=$(jq -c --argjson p "$pick" '. + [$p.id]' <<<"$seen")
    pick=""
  done
  if [ -z "$pick" ]; then
    echo "art-wallpaper: no painting found" >&2
    exit 1
  fi
  if [ "$(jq -r '.source' <<<"$pick")" = wikipedia ]; then
    intro=$(wiki_intro "$(jq -r '.url' <<<"$pick")") || intro=""
    pick=$(jq -c --arg d "$intro" '.description = $d' <<<"$pick")
  fi

  id=$(jq -r '.id' <<<"$pick")
  fetch -o "$cache/$id.jpg.tmp" "$(jq -r '.image' <<<"$pick")"
  mv "$cache/$id.jpg.tmp" "$cache/$id.jpg"
  wall=$(wall_colour "$cache/$id.jpg")
  backdrop=""
  if dark_on_light "$cache/$id.jpg"; then
    backdrop=$wall
    fill_backdrop "$cache/$id.jpg" "$backdrop"
  fi

  jq --arg file "$id.jpg" --arg wall "$wall" '. + {file: $file, wall: $wall}' <<<"$pick" >"$cache/current.json.tmp"
  mv "$cache/current.json.tmp" "$cache/current.json"
  jq -c --arg at "$(date -Iseconds)" '. + {shown: $at}' "$cache/current.json" >>"$cache/history.jsonl"

  # Keep the current and previous painting's files; quickshell crossfades
  # from the previous one.
  keep=$(tail -n 2 "$cache/history.jsonl" | jq -r '.id')
  for f in "$cache"/*.jpg "$cache"/*.tif; do
    [ -e "$f" ] || continue
    name=${f##*/}
    grep -qx "${name%%.*}" <<<"$keep" || rm -f "$f"
  done

  info

  # The wallpaper is already up; the guide and the full scan are extras, so
  # a failure in either is logged, not fatal. The guide first: it's quicker
  # (~5 s) than a big scan. Typical scan: 126 MB TIFF, ~3 s download, <1 s
  # to convert, 12 MB JPEG.
  if ! fetch_guide "$id"; then
    echo "art-wallpaper: guide failed for $id" >&2
  fi
  if ! fetch_full "$id" "$backdrop"; then
    echo "art-wallpaper: full-resolution download failed for $id" >&2
  fi
}

# A random unseen painting from famous.json, or nothing.
pick_famous() {
  local list
  list=$(famous_list) || return 1
  jq -c --argjson seen "$seen" --arg nude "$nude_re" '.[]
      | select(.id as $id | $seen | index($id) | not)
      | select(.title | test($nude; "i") | not)' "$list" | shuf -n 1
}

# famous.json's path, rebuilding it first when missing or over 30 days old.
# A failed rebuild keeps the old list.
famous_list() {
  local list="$cache/famous.json"
  if [ ! -s "$list" ] || [ -n "$(find "$list" -mtime +30)" ]; then
    if build_famous "$list.tmp"; then
      mv "$list.tmp" "$list"
    else
      rm -f "$list.tmp"
      echo "art-wallpaper: couldn't rebuild the famous list" >&2
    fi
  fi
  [ -s "$list" ] && echo "$list"
}

# Called in a condition, where errexit is off: every step returns on failure.
build_famous() {
  local out=$1 tmp batch i
  tmp=$(mktemp -d -p "$work")

  curl -fsS --retry 2 --max-time 120 -A "$ua" -G "$qlever" \
    -H 'Accept: application/sparql-results+json' \
    --data-urlencode "query=$famous_query" -o "$tmp/raw.json" || return 1
  jq -c '.results.bindings[] | map_values(.value) | {
      id: (.item | sub(".*/"; "")), title: .t, artist: .a, date: (.y // ""),
      wp: (.wp // ""), collection: (.coll // ""), links: (.n | tonumber)}' \
    "$tmp/raw.json" >"$tmp/rows.jsonl" || return 1
  [ -s "$tmp/rows.jsonl" ] || return 1

  # P18 is a percent-encoded Special:FilePath URL; Commons wants the plain
  # name. printf %b decodes it byte by byte, so UTF-8 comes out whole.
  jq -r '.results.bindings[].img.value | sub(".*/Special:FilePath/"; "File:")' "$tmp/raw.json" \
    | while IFS= read -r t; do printf '%b\n' "${t//%/\\x}"; done >"$tmp/names.txt"

  mapfile -t names <"$tmp/names.txt"
  for ((i = 0; i < ${#names[@]}; i += 50)); do
    # Back to back, Commons answered 429 to some of the 25 calls.
    [ "$i" -eq 0 ] || sleep 2
    batch=$(printf '%s|' "${names[@]:i:50}")
    # Keyed by the name we sent: map Commons' normalised titles back.
    fetch -G "$commons" -d action=query -d format=json -d formatversion=2 \
      -d prop=imageinfo -d iiprop='url|size|mime' -d iiurlwidth=3840 \
      --data-urlencode "titles=${batch%|}" \
      | jq -c '([.query.pages[] | select(.imageinfo)
            | {key: .title, value: (.imageinfo[0] | {width, height, size, mime, url, thumburl})}]
          | from_entries) as $m
        | $m + ([(.query.normalized // [])[] | select($m[.to]) | {key: .from, value: $m[.to]}] | from_entries)' \
        >>"$tmp/info.jsonl" || return 1
  done

  jq -n --rawfile names "$tmp/names.txt" --slurpfile rows "$tmp/rows.jsonl" --slurpfile info "$tmp/info.jsonl" '
    ($info | add) as $m | ($names | split("\n")) as $n
    | [range(0; $rows | length) as $i
        | $m[$n[$i]] as $ii
        | select($ii and $ii.width >= 2400
            and $ii.width / $ii.height >= 1.25 and $ii.width / $ii.height <= 2.1)
        # Below 3840px wide the "thumbnail" is the original file: a TIFF
        # there would be unreadable by quickshell.
        | select($ii.width > 3840 or $ii.mime == "image/jpeg" or $ii.mime == "image/png")
        | ($ii.url | sub("\\?.*$"; "")) as $orig
        | ($orig | sub("/commons/"; "/commons/thumb/") + "/960px-" + ($orig | sub(".*/"; ""))) as $web
        | $rows[$i] as $r
        | {
            id: $r.id,
            source: "wikipedia",
            title: $r.title,
            artist: $r.artist,
            date: $r.date,
            culture: "",
            url: (if $r.wp != "" then $r.wp else "https://www.wikidata.org/wiki/\($r.id)" end),
            image: ($ii.thumburl // $ii.url | sub("\\?.*$"; "")),
            webImage: (if $ii.mime == "image/tiff" then $web + ".jpg" else $web end),
            size: "",
            # Over ~300 MB (some Google Art Project scans) is too slow to
            # fetch daily for a zoom.
            fullImage: (if $ii.width > 3840 and $ii.size < 300000000 then $orig else "" end),
            description: "",
            did_you_know: "",
            technique: "",
            tombstone: ([$r.title, $r.date, $r.artist, $r.collection] | map(select(. != "")) | join(". ")),
            links: $r.links
          }]' >"$out" || return 1
  [ "$(jq length "$out")" -gt 0 ]
}

famous_query='PREFIX wd: <http://www.wikidata.org/entity/>
PREFIX wdt: <http://www.wikidata.org/prop/direct/>
PREFIX wikibase: <http://wikiba.se/ontology#>
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
PREFIX schema: <http://schema.org/>
SELECT ?item (SAMPLE(?title) AS ?t) (SAMPLE(?artist) AS ?a) (MIN(?year) AS ?y)
       (SAMPLE(?image) AS ?img) (SAMPLE(?article) AS ?wp) (SAMPLE(?links) AS ?n)
       (SAMPLE(?collection) AS ?coll) WHERE {
  ?item wdt:P31 wd:Q3305213; wikibase:sitelinks ?links .
  FILTER(?links >= 10)
  ?item wdt:P18 ?image; wdt:P170 ?creator .
  ?creator wdt:P570 ?died . FILTER(YEAR(?died) < 1930)
  # nude (genre), nudity, female nudity, male nudity, male nudity in art,
  # erotic art
  FILTER NOT EXISTS { ?item wdt:P180|wdt:P136 ?nude .
    VALUES ?nude { wd:Q40446 wd:Q10791 wd:Q121066575 wd:Q5804321 wd:Q1317896 wd:Q1168168 } }
  ?item rdfs:label ?title . FILTER(LANG(?title) = "en")
  ?creator rdfs:label ?artist . FILTER(LANG(?artist) = "en")
  OPTIONAL { ?item wdt:P571 ?inception . BIND(YEAR(?inception) AS ?year) }
  OPTIONAL { ?article schema:about ?item; schema:isPartOf <https://en.wikipedia.org/> }
  OPTIONAL { ?item wdt:P195 ?c . ?c rdfs:label ?collection . FILTER(LANG(?collection) = "en") }
} GROUP BY ?item'

# The intro of an English Wikipedia article, as plain text.
wiki_intro() {
  local url=$1 t
  case $url in https://en.wikipedia.org/wiki/*) ;; *) return 1 ;; esac
  t=${url##*/}
  fetch -G https://en.wikipedia.org/w/api.php -d action=query -d format=json -d formatversion=2 \
    -d prop=extracts -d exintro=1 -d explaintext=1 -d redirects=1 \
    --data-urlencode "titles=$(printf '%b' "${t//%/\\x}")" \
    | jq -r '.query.pages[0].extract // ""'
}

# A random landscape painting from Cleveland, not in $seen, or nothing.
pick_cleveland() {
  local total skip pick=""
  total=$(fetch "$api?$filter&limit=1" | jq '.info.total') || return 1

  # About 11 in 100 paintings are landscape and big enough, so try a few pages.
  # Of those ~436, 60% are East or South Asian (handscrolls, album leaves and
  # Indian miniatures are wide), so they kept coming up; they're dropped, which
  # leaves ~170.
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    skip=$(shuf -i "0-$((total - 100))" -n 1)
    pick=$(fetch "$api?$filter&limit=100&skip=$skip&fields=id,title,creation_date,creators,culture,images,url,description,did_you_know,technique,tombstone" \
      | jq -c --argjson seen "$seen" --arg nude "$nude_re" '.data[]
          | select(.images.print != null)
          | select(.id as $id | $seen | index($id) | not)
          | select(.title | test($nude; "i") | not)
          | select((.culture[0] // "") | test("\\b(China|Japan|Korea|India|Mughal|Deccan|Kashmir|Tibet|Nepal|Bhutan|Pakistan|Bangladesh|Sri Lanka|Burma|Myanmar|Thailand|Cambodia|Vietnam|Indonesia|Mongolia)\\b") | not)
          # One record (2026-10) has an empty width; tonumber on it killed the run.
          | (.images.print.width | tonumber? // 0) as $w
          | (.images.print.height | tonumber? // 1) as $h
          | select($w >= 2400 and $w / $h >= 1.25 and $w / $h <= 2.1)
          | {
              id,
              source: "cma",
              title,
              artist: ((.creators[0].description // .culture[0] // "Unknown artist") | sub(" \\(.*$"; "")),
              date: (.creation_date // ""),
              culture: (.culture[0] // ""),
              url,
              image: .images.print.url,
              webImage: (.images.web.url // ""),
              # Size of the painting itself, not its mount or album page:
              # first label that matches, in this order, else the first
              # measurement in cm.
              size: ((.tombstone // "") as $t
                | first(("image", "each painting", "painting", "unframed", "sheet", "overall")
                    | . as $l | $t | capture($l + ": (?<d>[0-9.]+ x [0-9.]+ cm)").d)
                  // first($t | capture("(?<d>[0-9.]+ x [0-9.]+ cm)").d) // ""),
              fullImage: (.images.full.url // ""),
              description: ((.description // "") | gsub("<[^>]*>"; "")),
              did_you_know: ((.did_you_know // "") | gsub("<[^>]*>"; "")),
              technique: (.technique // ""),
              tombstone: (.tombstone // "")
            }' \
      | shuf -n 1) || pick=""
    [ -n "$pick" ] && break
  done
  [ -n "$pick" ] || return 1
  echo "$pick"
}

# Exit 0 if the painting shows nudity, 1 if not (or no key to check
# with), 2 if the check couldn't run. Looks at the ~960px web image.
looks_nude() {
  local pick=$1 web tmp verdict
  [ -r "$keyfile" ] || return 1
  web=$(jq -r '.webImage // ""' <<<"$pick")
  [ -n "$web" ] || return 2
  tmp=$(mktemp -d -p "$work")
  fetch -o "$tmp/web.jpg" "$web" || return 2
  inline_image "$tmp/web.jpg" 640 "$tmp/img.b64" || return 2
  jq -n --arg model "$model" --rawfile img "$tmp/img.b64" \
    '{model: $model, max_tokens: 1000, reasoning: {effort: "low"},
      response_format: {type: "json_schema", json_schema: {name: "check", strict: true, schema: {
        type: "object", additionalProperties: false, required: ["nudity"],
        properties: {nudity: {type: "boolean"}}}}},
      messages: [{role: "user", content: [
        {type: "text", text: "This painting will be a family desktop wallpaper that children see. Is any figure nude or partly nude: bare breasts, bare buttocks or genitals, including classical and mythological nudes and small background figures? Bare chests of men, bare arms, legs and feet, and nude infant cherubs (putti) do not count. Answer {\"nudity\": true} or {\"nudity\": false}."},
        {type: "image_url", image_url: {url: ("data:image/jpeg;base64," + $img)}}]}]}' >"$tmp/body.json" || return 2
  verdict=$(openrouter "$tmp/body.json" | jq -r '.nudity | tostring') || return 2
  case $verdict in
    true) return 0 ;;
    false) return 1 ;;
    *) return 2 ;;
  esac
}

# Base64 of a JPEG copy of $1 at most $2px on the long edge, into $3.
inline_image() {
  vips thumbnail "$1" "$3.jpg[Q=80,strip]" "$2" --size down || return 1
  base64 -w0 "$3.jpg" >"$3"
}

# POST the request body in file $1; print the reply's message content.
# The key goes in via a header file so it never shows up in `ps`, and the
# body via a file since an inline image passes the 128 KB argument limit.
openrouter() {
  curl -fsS --retry 2 https://openrouter.ai/api/v1/chat/completions \
    -H @<(printf 'Authorization: Bearer %s\n' "$(<"$keyfile")") \
    -H 'Content-Type: application/json' -H 'X-Title: art-wallpaper' --data-binary @"$1" \
    | jq -r '.choices[0].message.content // ""'
}

# The gallery wall a painting hangs on when it doesn't fill a screen (the
# ultrawide), and the fill for a dark painting's light backdrop: the most
# common of 5 colour clusters in the centre 60% (so museum backdrops and
# mounts don't win), saturation x0.6, lightness fixed at 22% so every wall
# reads as the same muted tone whatever the painting.
wall_colour() {
  local dom
  dom=$(magick "$1" -gravity center -crop 60%x60%+0+0 +repage -scale 200x200 -colors 5 -depth 8 \
    -format %c histogram:info: | sort -rn | awk 'NR == 1 { print $3 }')
  magick xc:"$dom" -colorspace HSL -channel G -evaluate multiply 0.6 -channel B -evaluate set 22% \
    +channel -colorspace sRGB -depth 8 -format '#%[hex:p{0,0}]' info:
}

# A dark painting photographed on the museum's light backdrop (an oval canvas,
# a panel with margins) gets a bright frame around a dark wallpaper: true if
# the centre is dark and all four corners light. One corner is not enough: a
# white paint chip in the top left of an edge-to-edge canvas (CMA 133151,
# 2026-10) passed that test and the fill then flooded the whole painting.
dark_on_light() {
  local f=$1 centre corners
  centre=$(magick "$f" -gravity center -crop 50%x50%+0+0 -colorspace Gray -format '%[fx:mean]' info:)
  corners=$(for g in NorthWest NorthEast SouthWest SouthEast; do
    magick "$f" -gravity "$g" -crop 2%x2%+0+0 -colorspace Gray -format '%[fx:mean]\n' info:
  done)
  awk -v m="$centre" 'BEGIN { min = 1 } { if ($1 < min) min = $1 } END { exit !(m < 0.35 && min > 0.6) }' <<<"$corners"
}

# Flood the backdrop in one pass from a 1px frame in the corner colour, which
# joins all four corners. Filling corner by corner breaks: the second fill
# starts on the dark colour the first one laid down and spreads into the
# painting. 40% fuzz also takes the grey shadow ring an oval canvas casts.
# If the fill leaves a near-flat image it has eaten the painting, so the
# original is kept.
fill_backdrop() {
  local f=$1 colour=$2 sd
  magick "$f" -bordercolor '%[pixel:p{0,0}]' -border 1 -fuzz 40% -fill "$colour" \
    -draw 'color 0,0 floodfill' -shave 1 -quality 90 "${f%.jpg}.fill.jpg"
  sd=$(magick "${f%.jpg}.fill.jpg" -scale 400x400 -colorspace Gray -format '%[fx:standard_deviation]' info:)
  if awk -v s="$sd" 'BEGIN { exit !(s < 0.02) }'; then
    echo "art-wallpaper: backdrop fill flattened ${f##*/} (sd $sd), keeping the original" >&2
    rm -f "${f%.jpg}.fill.jpg"
    return 0
  fi
  mv "${f%.jpg}.fill.jpg" "$f"
}

# The source file may be a TIFF (CMA) or a JPEG/PNG (Commons); vips reads
# by content, so the .tif name doesn't matter.
fetch_full() {
  local id=$1 backdrop=$2 url
  url=$(jq -r '.fullImage // ""' "$cache/current.json")
  [ -n "$url" ] || return 0
  fetch -o "$cache/$id.full.tif" "$url"
  vips colourspace "$cache/$id.full.tif" "$cache/$id.full.part.jpg[Q=90,optimize_coding]" srgb
  # A GPU texture tops out at 16384px a side; quickshell can't show more.
  if [ "$(vipsheader -f width "$cache/$id.full.part.jpg")" -gt 16384 ] \
    || [ "$(vipsheader -f height "$cache/$id.full.part.jpg")" -gt 16384 ]; then
    vips thumbnail "$cache/$id.full.part.jpg" "$cache/$id.full.small.jpg[Q=90,optimize_coding]" 16384 --size down
    mv "$cache/$id.full.small.jpg" "$cache/$id.full.part.jpg"
  fi
  rm -f "$cache/$id.full.tif"
  if [ -n "$backdrop" ]; then
    fill_backdrop "$cache/$id.full.part.jpg" "$backdrop"
  fi
  mv "$cache/$id.full.part.jpg" "$cache/$id.full.jpg"
  set_current "$id" full "$id.full.jpg"
}

# Add key=value to current.json (--arg for a string, --argjson for JSON),
# unless another `next` has replaced the painting meanwhile. Ids are CMA
# numbers or Wikidata Q-ids, so they're compared as strings.
set_current() {
  local id=$1 key=$2 value=$3 kind=${4:---arg}
  jq --arg id "$id" --arg key "$key" "$kind" value "$value" \
    'if (.id | tostring) == $id then .[$key] = $value else . end' \
    "$cache/current.json" >"$cache/current.json.tmp"
  mv "$cache/current.json.tmp" "$cache/current.json"
}

fetch_guide() {
  local id=$1 tmp guide
  if [ ! -r "$keyfile" ]; then
    echo "art-wallpaper: no OpenRouter key at $keyfile, skipping the guide" >&2
    return 0
  fi
  tmp=$(mktemp -d -p "$work")
  jq '{title, artist, date, size, technique, tombstone, description, did_you_know}' "$cache/current.json" >"$tmp/record.json"
  # With the image the model can point at details that are really there.
  inline_image "$cache/$(jq -r '.file' "$cache/current.json")" 900 "$tmp/img.b64" || return 1
  jq -n --arg model "$model" --arg sys "$guide_prompt" --rawfile rec "$tmp/record.json" \
    --rawfile img "$tmp/img.b64" --argjson schema "$guide_schema" \
    '{model: $model, max_tokens: 2000, reasoning: {effort: "low"},
      response_format: {type: "json_schema", json_schema: {name: "guide", strict: true, schema: $schema}},
      messages: [{role: "system", content: $sys}, {role: "user", content: [
        {type: "text", text: $rec},
        {type: "image_url", image_url: {url: ("data:image/jpeg;base64," + $img)}}]}]}' >"$tmp/body.json" || return 1
  guide=$(openrouter "$tmp/body.json" \
    | jq -c 'select(.hook and .why and .find and .deeper)
        | .why |= .[:3] | .find |= .[:3]') || return 1
  [ -n "$guide" ] || return 1
  set_current "$id" guide "$guide" --argjson
  set_current "$id" guideModel "$model"
}

guide_prompt='You are a museum docent writing a quick guide for a smart reader with ADHD who has this painting as their desktop wallpaper and can zoom into it. You get the record (from the museum, or the intro of the painting'"'"'s Wikipedia article) and the image.

Rules: plain English, concrete, no puffery, no em dashes. Ground facts in the record and what is visible in the image. You may add well-established general context about the tradition, period or artist, but never invent specifics about this object (dates, provenance, owners, attributions); if uncertain, say so.

Fields:
- hook: one sentence, under 20 words, the single most interesting thing about this painting.
- why: exactly 3 items. lead is 1 to 3 words naming the point; text is under 15 words.
- find: exactly 3 visible details worth zooming into, each under 15 words, saying where to look (e.g. "upper left"). Only details you can see in the image.
- deeper: 150 to 250 words of markdown for going further: the tradition and period, how this work fits, what the record says that the bullets left out. No headings. 3 or 4 short paragraphs, each starting with a bold lead-in of 2 to 4 words. Do not repeat the bullets.'

guide_schema='{
  "type": "object",
  "additionalProperties": false,
  "required": ["hook", "why", "find", "deeper"],
  "properties": {
    "hook": {"type": "string"},
    "why": {"type": "array", "minItems": 3, "maxItems": 3, "items": {
      "type": "object", "additionalProperties": false, "required": ["lead", "text"],
      "properties": {"lead": {"type": "string"}, "text": {"type": "string"}}}},
    "find": {"type": "array", "minItems": 3, "maxItems": 3, "items": {"type": "string"}},
    "deeper": {"type": "string"}
  }
}'

about() {
  info
  jq -r '[
      (.guide // empty | "\n\(.hook)",
        "\nWHY IT MATTERS", (.why[] | "- \(.lead): \(.text)"),
        "\nFIND IT", (.find[] | "- \(.)"),
        "\nGOING DEEPER (AI)", .deeper),
      (if .did_you_know != "" then "\nDid you know: \(.did_you_know)" else empty end),
      (if .description != "" then "\n\(.description)" else empty end)
    ] | join("\n")' "$cache/current.json"
}

info() {
  jq -r '"\(.title)\n\(.artist)\(if .date != "" then ", \(.date)" else "" end)\n\(.url)"' "$cache/current.json"
}

pin() {
  if [ "${1:-}" = "--new" ]; then
    next >/dev/null
    shift
  fi
  out="${1:-$HOME/.config/nixpkgs/pkgs/art-wallpaper/pinned.json}"
  # Same bytes fetchurl will download, so this hash is the one it checks.
  hash=$(nix hash file --type sha256 --sri "$cache/$(jq -r '.file' "$cache/current.json")")
  jq --arg hash "$hash" '{id, source, title, artist, date, size, wall, url, image, webImage, description, did_you_know, technique, tombstone, guide, guideModel, hash: $hash}' \
    "$cache/current.json" >"$out"
  echo "pinned to $out:"
  info
}

refresh() {
  mkdir -p "$cache"
  if build_famous "$cache/famous.json.tmp"; then
    mv "$cache/famous.json.tmp" "$cache/famous.json"
    echo "famous list: $(jq length "$cache/famous.json") paintings"
  else
    rm -f "$cache/famous.json.tmp"
    echo "art-wallpaper: couldn't rebuild the famous list" >&2
    exit 1
  fi
}

case "${1:-next}" in
  next) next ;;
  info) info ;;
  about) about ;;
  guide) fetch_guide "$(jq -r '.id' "$cache/current.json")" && about ;;
  refresh) refresh ;;
  pin)
    shift
    pin "$@"
    ;;
  open) xdg-open "$(jq -r '.url' "$cache/current.json")" ;;
  *)
    echo "usage: art-wallpaper [next|info|about|guide|open|refresh|pin [--new] [FILE]]" >&2
    exit 2
    ;;
esac
