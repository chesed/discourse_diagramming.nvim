--- Minimal TOML subset reader (pure Lua, no dependencies).
---
--- Supports exactly what taxonomy files need:
---   * comments (# to end of line, outside strings)
---   * table headers: [a.b.c]  (dotted keys create nested maps)
---   * array-of-tables headers: [[a.b]]  (node becomes an array of tables)
---   * key = "basic string"  (escapes: \b \t \n \f \r \" \\ \uXXXX)
---   * key = 'literal string'
---   * key = [ "a", "b" ]    (arrays of strings only)
--- Deliberately unsupported (error, never silent misread):
---   * inline tables { ... }, multi-line strings, integers/floats/booleans,
---     dates, nested arrays, mixed-type arrays.

local M = {}

--- Decode a basic-string body (already stripped of its quotes) into text.
local function decode_basic(body)
  local out = {}
  local i = 1
  while i <= #body do
    local c = body:sub(i, i)
    if c == "\\" then
      local esc = body:sub(i + 1, i + 1)
      if esc == "u" then
        local hex = body:match("^\\u(%x%x%x%x)", i + 1)
        if hex then
          local cp = tonumber(hex, 16)
          local b
          if cp < 0x80 then
            b = string.char(cp)
          elseif cp < 0x800 then
            b = string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
          elseif cp < 0x10000 then
            b = string.char(
              0xE0 + math.floor(cp / 4096),
              0x80 + math.floor(cp / 64) % 64,
              0x80 + cp % 64
            )
          else
            b = string.char(
              0xF0 + math.floor(cp / 262144),
              0x80 + math.floor(cp / 4096) % 64,
              0x80 + math.floor(cp / 64) % 64,
              0x80 + cp % 64
            )
          end
          out[#out + 1] = b
          i = i + 6
          goto cont
        end
      end
      local map = { b = "\b", t = "\t", n = "\n", f = "\f", r = "\r" }
      out[#out + 1] = map[esc] or esc
      i = i + 2
      goto cont
    end
    out[#out + 1] = c
    i = i + 1
    ::cont::
  end
  return table.concat(out)
end

--- Find the closing quote of a basic string starting at s (1-based, s is the
--- opening quote). Returns closing position or nil.
local function find_close(text, s)
  local i = s + 1
  while i <= #text do
    local c = text:sub(i, i)
    if c == "\\" then
      i = i + 2
      goto cont
    end
    if c == '"' then
      return i
    end
    i = i + 1
    ::cont::
  end
  return nil
end

--- Split a dotted key ("a.b" or "a.\"b c\"") into segments.
local function split_key(key)
  local parts = {}
  local i = 1
  while i <= #key do
    local c = key:sub(i, i)
    if c == '"' then
      local finish = find_close(key, i)
      if not finish then
        error(("toml: unterminated quoted key segment in %q"):format(key), 0)
      end
      parts[#parts + 1] = decode_basic(key:sub(i + 1, finish - 1))
      i = finish + 1
      if key:sub(i, i) == "." then
        i = i + 1
      end
    elseif c == "." then
      i = i + 1
    else
      local finish = key:find(".", i, true)
      if not finish then
        parts[#parts + 1] = (key:sub(i):gsub("^%s+", ""):gsub("%s+$", ""))
        break
      end
      parts[#parts + 1] = (key:sub(i, finish - 1):gsub("^%s+", ""):gsub("%s+$", ""))
      i = finish + 1
    end
  end
  return parts
end

local function set_leaf(target, parts, value, line_no)
  local cur = target
  for _, part in ipairs(parts) do
    if cur[part] == nil then
      cur[part] = {}
    elseif type(cur[part]) ~= "table" then
      error(("toml: key %q is not a table at line %d"):format(part, line_no), 0)
    end
    cur = cur[part]
  end
  return cur
end

--- Parse an array value ([ "a", "b" ]) of strings.
local function parse_array(value, line_no)
  local inner = value:sub(2, -2)
  local arr = {}
  local i = 1
  while i <= #inner do
    local c = inner:sub(i, i)
    if c == '"' then
      local finish = find_close(inner, i)
      if not finish then
        error(("toml: unterminated string in array at line %d"):format(line_no), 0)
      end
      arr[#arr + 1] = decode_basic(inner:sub(i + 1, finish - 1))
      i = finish + 1
    elseif c:match("%s") or c == "," then
      i = i + 1
    else
      error(("toml: unsupported array element at line %d: %q"):format(line_no, inner), 0)
    end
  end
  return arr
end

--- Parse a TOML subset string into nested Lua tables.
---@param text string
---@return table
function M.parse(text)
  local root = {}
  local current = root
  local line_no = 0

  for raw_line in (text .. "\n"):gmatch("([^\n]*)\n") do
    line_no = line_no + 1
    local line = raw_line:gsub("^%s+", "")

    -- strip comments outside strings
    local in_str, quote, cut = false, nil, nil
    for i = 1, #line do
      local c = line:sub(i, i)
      if in_str then
        if c == quote and line:sub(i - 1, i - 1) ~= "\\" then
          in_str = false
        end
      elseif c == '"' or c == "'" then
        in_str, quote = true, c
      elseif c == "#" then
        cut = i
        break
      end
    end
    if cut then
      line = line:sub(1, cut - 1)
    end
    line = (line:gsub("%s+$", ""))
    if line == "" then
      goto continue
    end

    local aot = line:match("^%[%[(.+)%]%]$")
    if aot then
      local parts = split_key(aot)
      local cur = root
      for _, part in ipairs(parts) do
        if cur[part] == nil then
          cur[part] = {}
        elseif type(cur[part]) ~= "table" then
          error(("toml: [[%s]] conflicts with map at line %d"):format(aot, line_no), 0)
        end
        cur = cur[part]
      end
      local entry = {}
      cur[#cur + 1] = entry
      current = entry
      goto continue
    end

    local hdr = line:match("^%[(.+)%]$")
    if hdr then
      local parts = split_key(hdr)
      local cur = root
      for _, part in ipairs(parts) do
        if cur[part] == nil then
          cur[part] = {}
        elseif type(cur[part]) ~= "table" then
          error(("toml: header %q conflicts at line %d"):format(hdr, line_no), 0)
        end
        cur = cur[part]
      end
      current = cur
      goto continue
    end

    local eq = nil
    local in_str2, quote2 = false, nil
    for i = 1, #line do
      local c = line:sub(i, i)
      if in_str2 then
        if c == quote2 and line:sub(i - 1, i - 1) ~= "\\" then
          in_str2 = false
        end
      elseif c == '"' or c == "'" then
        in_str2, quote2 = true, c
      elseif c == "=" and not in_str2 then
        eq = i
        break
      end
    end
    if not eq then
      error(("toml: malformed line %d: %q"):format(line_no, line), 0)
    end
    local key = (line:sub(1, eq - 1):gsub("^%s+", ""):gsub("%s+$", ""))
    local value = (line:sub(eq + 1):gsub("^%s+", ""):gsub("%s+$", ""))
    if key == "" then
      error(("toml: empty key at line %d"):format(line_no), 0)
    end

    local kparts = split_key(key)
    local target = current
    for i = 1, #kparts - 1 do
      if target[kparts[i]] == nil then
        target[kparts[i]] = {}
      end
      target = target[kparts[i]]
    end
    local leaf = kparts[#kparts]

    if value:sub(1, 1) == '"' then
      local finish = find_close(value, 1)
      if not finish then
        error(("toml: unterminated string at line %d"):format(line_no), 0)
      end
      target[leaf] = decode_basic(value:sub(2, finish - 1))
    elseif value:sub(1, 1) == "'" then
      target[leaf] = value:sub(2, -2)
    elseif value:sub(1, 1) == "[" then
      target[leaf] = parse_array(value, line_no)
    else
      error(("toml: unsupported value at line %d: %q"):format(line_no, value), 0)
    end
    ::continue::
  end

  return root
end

--- Read and parse a TOML file.
---@param path string
---@return table
function M.read(path)
  local f = assert(io.open(path, "r"))
  local text = f:read("a")
  f:close()
  return M.parse(text)
end

return M