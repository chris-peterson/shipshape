# Sets "autoUpdate": true on each pending marketplace's extraKnownMarketplaces
# entry in settings.json, by editing the file's text rather than re-serializing
# it, so every byte outside the edited entries comes back as it was: blank-line
# groups, indentation, key order, line endings. rig reads the blank-line groups
# in enabledPlugins, and a source-controlled settings.json otherwise gets a
# whole-file diff for a one-field change.
#
# Run as: jq -Rsj --argjson pending '[names]' --argjson known <known_marketplaces> -f
# Input is the raw text of settings.json, which must already parse as an object;
# output is the edited text. An entry that exists gains only autoUpdate; one that
# doesn't is added as {source, autoUpdate}; extraKnownMarketplaces is added where
# missing. The caller checks that jq reads the result as the value it expects
# before it replaces the file, so a misplaced edit is refused, never written.
#
# Offsets are codepoints throughout: match's, and string slicing's.

. as $S

# Lexical tokens with offsets. Whitespace falls between them; a string token
# keeps its quotes and escapes as written.
| [match("\"(?:[^\"\\\\]|\\\\.)*\"|[{}\\[\\]:,]|[^\\s{}\\[\\]:,\"]+"; "g")
   | {s: .string, o: .offset, l: .length}] as $raw

# Each token's depth: an opener and its closer share their container's depth,
# and what sits between them is one deeper.
| (reduce $raw[] as $t ({d: 0, out: []};
    if $t.s == "{" or $t.s == "[" then .out += [$t + {d: .d}] | .d += 1
    elif $t.s == "}" or $t.s == "]" then .d -= 1 | .out += [$t + {d: .d}]
    else .out += [$t + {d: .d}] end) | .out) as $T

| ($S | test("\r\n")) as $crlf
| (if $crlf then "\r\n" else "\n" end) as $nl

| def closer($i): first(range($i + 1; $T | length) as $j
      | select($T[$j].d == $T[$i].d and ($T[$j].s == "}" or $T[$j].s == "]")) | $j);
  def is_open($i): $T[$i].s == "{";
  # Token index of each member key directly inside the object opened at $i.
  def keys_in($i): ($T[$i].d + 1) as $d
    | [range($i + 1; closer($i)) as $j
       | select($T[$j].d == $d and ($T[$j].s | startswith("\"")) and $T[$j + 1].s == ":") | $j];
  def key_at($i; $name): [keys_in($i)[] | select(($T[.].s | fromjson) == $name)]
    | if length > 1 then error("duplicate key \($name)") else .[0] end;
  def end_of($v): if $T[$v].s == "{" or $T[$v].s == "[" then closer($v) else $v end;
  def stop($i): $T[$i].o + $T[$i].l;

  # The whitespace that starts the line holding offset $o.
  def indent_at($o): $S[0:$o] | ([match("\n"; "g").offset] | last // -1) as $n
    | .[$n + 1:] | (match("^[ \t]*").string);
  def multiline($i): $S[$T[$i].o:stop(closer($i))] | test("\n");

  # One indent step, from the root's first member; two spaces where it has none.
  (if (keys_in(0) | length) > 0 and multiline(0)
   then (indent_at($T[keys_in(0)[0]].o) | if . == "" then "  " else . end)
   else "  " end) as $unit

  # A value as text, its nested lines indented from $ind.
  | def render($ind):
      if type == "object" and length > 0 then
        "{" + $nl
        + ([to_entries[] | $ind + $unit + (.key | tojson) + ": " + (.value | render($ind + $unit))]
           | join("," + $nl))
        + $nl + $ind + "}"
      elif type == "array" and length > 0 then
        "[" + $nl + ([.[] | $ind + $unit + render($ind + $unit)] | join("," + $nl)) + $nl + $ind + "]"
      else tojson end;

  # An edit is {at, to, text}: replace [at, to) with text.
  # Members added to the end of the object opened at $i, matching its layout.
  def append($i; $members):
    closer($i) as $c
    | (keys_in($i)) as $ks
    | if ($members | length) == 0 then empty
      elif multiline($i) then
        (if ($ks | length) > 0 then indent_at($T[$ks[0]].o) else indent_at($T[$i].o) + $unit end) as $mi
        | ($members | to_entries | map($mi + (.key | tojson) + ": " + (.value | render($mi)))) as $lines
        | if ($ks | length) > 0
          then {at: stop($c - 1), to: stop($c - 1), text: ([""] + $lines | join("," + $nl))}
          else {at: stop($i), to: $T[$c].o, text: $nl + ($lines | join("," + $nl)) + $nl + indent_at($T[$i].o)} end
      elif ($ks | length) > 0 then
        {at: stop($c - 1), to: stop($c - 1),
         text: ($members | to_entries | map(", " + (.key | tojson) + ": " + (.value | tojson)) | join(""))}
      elif $i == 0 then
        # A root with nothing in it yet takes the multiline shape.
        {at: stop($i), to: $T[$c].o,
         text: $nl + ($members | to_entries | map($unit + (.key | tojson) + ": " + (.value | render($unit))) | join("," + $nl)) + $nl}
      else
        {at: stop($i), to: $T[$c].o,
         text: ($members | to_entries | map((.key | tojson) + ": " + (.value | tojson)) | join(", "))}
      end;

  # Replace the value of the member whose key token is $k.
  def replace($k; $value):
    ($k + 2) as $v
    | {at: $T[$v].o, to: stop(end_of($v)), text: ($value | render(indent_at($T[$k].o)))};

  def entry($name): {source: $known[$name].source, autoUpdate: true};

  if $T[0].s != "{" then error("settings.json is not an object") else . end
  | key_at(0; "extraKnownMarketplaces") as $ek
  | [ if $ek == null then
        append(0; {extraKnownMarketplaces: (reduce $pending[] as $m ({}; .[$m] = entry($m)))})
      elif is_open($ek + 2) | not then
        replace($ek; reduce $pending[] as $m ({}; .[$m] = entry($m)))
      else
        ($ek + 2) as $o
        | ([$pending[] | select(key_at($o; .) == null)]) as $missing
        | append($o; reduce $missing[] as $m ({}; .[$m] = entry($m))),
          ($pending[] as $m | key_at($o; $m) as $mk
           | select($mk != null)
           | if is_open($mk + 2) | not then replace($mk; entry($m))
             else key_at($mk + 2; "autoUpdate") as $au
               | if $au == null then append($mk + 2; {autoUpdate: true})
                 else replace($au; true) end
             end)
      end ]
  # Apply from the end of the text back, so earlier offsets stay valid.
  | sort_by(-.at)
  | reduce .[] as $e ($S; .[0:$e.at] + $e.text + .[$e.to:])
