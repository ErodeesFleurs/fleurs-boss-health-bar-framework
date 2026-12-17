-- Shared by the postLoad script group and the HUD's require context.
local function priority(definition)
  local value = definition.priority
  return type(value) == "number" and value > -math.huge and value < math.huge and value or 0
end

local function wins(key, definition, forced, current)
  if forced ~= current.forced then return forced end
  local a, b = priority(definition), priority(current.definition)
  if a ~= b then return a > b end
  return key < current.key
end

function BossBarDefinitions(bosses, warn)
  local selected, conflicts = {}, nil
  if type(bosses) ~= "table" then
    if warn then sb.logWarn("[BossBar] registry.bosses must be an object") end
    return selected
  end

  for key, definition in pairs(bosses) do
    local kind = type(definition) == "table" and definition.monsterType
    if type(key) ~= "string" or type(kind) ~= "string" or kind == "" then
      if warn then sb.logWarn("[BossBar] invalid monster registration: %s", tostring(key)) end
    elseif definition.activation ~= nil and definition.activation ~= "native" and definition.activation ~= "forced" then
      if warn then sb.logWarn("[BossBar] invalid activation for %s: expected native or forced", key) end
    else
      local forced = definition.activation == "forced"
      local current = selected[kind]
      if not current then
        selected[kind] = {key = key, definition = definition, forced = forced}
      else
        local replace = wins(key, definition, forced, current)
        if warn then
          conflicts = conflicts or {}
          conflicts[replace and current.key or key] = kind
        end
        if replace then current.key, current.definition, current.forced = key, definition, forced end
      end
    end
  end

  -- In a three-way conflict, report the final winner, not a temporary one.
  if conflicts then
    for key, kind in pairs(conflicts) do
      sb.logWarn("[BossBar] conflicting definitions for %s: using %s, ignoring %s", kind, selected[kind].key, key)
    end
  end
  return selected
end
