require "/scripts/bossbar/definitions.lua"

local canvas, defaults, byMonsterType, fallback
local imageSizeCache = {}
local entries, byId, visible, nativeEntries
local screen, scale, dirty = nil, nil, true
local clock, nextDiscovery, nextNone = 0, 0, 0
local maxCount, discoveryInterval, noneInterval, hasForced
local empty <const> = {}
local floor <const> = math.floor
local huge <const> = math.huge
local red <const> = {201, 54, 54, 255}

local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, child in pairs(value) do result[key] = copy(child) end
  return result
end

-- Merge maps at load time. Arrays (notably phases and track) replace as a unit.
local function overlay(result, override)
  if type(override) ~= "table" then return result end
  for key, value in pairs(override) do
    if type(value) == "table" and type(result[key]) == "table"
        and #value == 0 and #result[key] == 0 then
      overlay(result[key], value)
    else
      result[key] = copy(value)
    end
  end
  return result
end

local function merge(base, override)
  return overlay(copy(base), override)
end

local function finiteNumber(value, fallback)
  if type(value) ~= "number" or not (value > -huge and value < huge) then
    return fallback
  end
  return value
end

local function clamp(value, minimum, maximum)
  if value < minimum then return minimum end
  if value > maximum then return maximum end
  return value
end

local function smoothToward(current, target, dt, timeConstant)
  if current == target or dt <= 0 then return current end
  if timeConstant <= 0 then return target end
  local nextValue = target + (current - target) * math.exp(-dt / timeConstant)
  if math.abs(nextValue - target) < 0.0005 then return target end
  return nextValue
end

local function linearToward(current, target, dt, fillTime)
  if dt <= 0 or fillTime <= 0 then return current end
  local step = dt / fillTime
  local difference = target - current
  if math.abs(difference) <= step then return target end
  return current + (difference < 0 and -step or step)
end

local function parseColor(value, fallback)
  if type(value) == "table" then
    return {
      finiteNumber(value[1], 255),
      finiteNumber(value[2], 255),
      finiteNumber(value[3], 255),
      finiteNumber(value[4], 255)
    }
  end
  if type(value) ~= "string" then return fallback end
  local hex = value:match("^#(%x%x%x%x%x%x)$")
  if hex then
    return {
      tonumber(hex:sub(1, 2), 16),
      tonumber(hex:sub(3, 4), 16),
      tonumber(hex:sub(5, 6), 16),
      255
    }
  end
  hex = value:match("^#(%x%x%x%x%x%x%x%x)$")
  if hex then
    return {
      tonumber(hex:sub(1, 2), 16),
      tonumber(hex:sub(3, 4), 16),
      tonumber(hex:sub(5, 6), 16),
      tonumber(hex:sub(7, 8), 16)
    }
  end
  hex = value:match("^#(%x)(%x)(%x)$")
  if hex then
    return {
      tonumber(hex:sub(1, 1) .. hex:sub(1, 1), 16),
      tonumber(hex:sub(2, 2) .. hex:sub(2, 2), 16),
      tonumber(hex:sub(3, 3) .. hex:sub(3, 3), 16),
      255
    }
  end
  return fallback
end

local builtinDefaults = {
  maxCount = 3,
  discoveryInterval = 0.2,
  screenMargin = 40,
  barWidth = 360,
  barHeight = 18,
  barSpacing = 12,
  fillSmoothing = 0.1,
  nameHeight = 16,
  subtitleHeight = 12,
  nameColor = "#f4f6fb",
  subtitleColor = "#aeb7c9",
  nameStyle = {font = "hobo", fontSize = 10, color = "#f4f6fb"},
  subtitleStyle = {font = "hobo", fontSize = 8, color = "#aeb7c9"},
}

local builtinDefaultStyle = {
  barWidth = 320,
  barHeight = 20,
  screenMargin = 40,
  anchor = "Bottom",
  fillMode = "left",
  showSubtitle = false,
  fillSmoothing = 0.1,
  nameHeight = 20,
  nameStyle = {
    font = "hobo",
    fontSize = 14,
    color = "#f4f6fb",
    backDirectives = "border=1;000;000"
  },
  backgroundColor = "#12141a",
  fillColor = "#c93636"
}

local defaultStyle

local function loadDefaultStyle()
  local style = copy(builtinDefaultStyle)
  local ok, config = pcall(root.assetJson, "/interface.config:specialDamageBar")
  if ok and type(config) == "table" then
    if type(config.background) == "string" and type(config.fill) == "string" then
      style.images = {background = config.background, fill = config.fill}
      local okBackground, background = pcall(root.imageSize, config.background)
      local okFill, fill = pcall(root.imageSize, config.fill)
      if okBackground and type(background) == "table" and okFill and type(fill) == "table" then
        style.nativeSpecialBar = true
        style.barWidth = background[1]
        style.barHeight = background[2]
        style.backgroundOffset = copy(config.backgroundOffset or {-background[1] * 0.5, 20})
        style.fillOffset = copy(config.fillOffset or {-background[1] * 0.5 + 3, 23})
        style.fillWidth = finiteNumber(config.fillWidth, background[1] - 6)
        style.fillHeight = fill[2]
        style.nameOffset = copy(config.nameOffset or {0, 30})
        style.multibarSpacing = finiteNumber(config.multibarSpacing, -style.backgroundOffset[1] * 2)
        style.multibarScreenEdgeOffset = finiteNumber(config.multibarScreenEdgeOffset, 20)
        style.fillTime = finiteNumber(config.fillTime, 2.0)
        style.nameStyle = {
          font = "hobo",
          fontSize = finiteNumber(config.nameSize, 18),
          color = config.nameColor or {255, 255, 255, 255},
          backDirectives = config.nameDirectives
        }
        if type(config.nameStyle) == "table" then
          overlay(style.nameStyle, config.nameStyle)
        elseif type(config.nameStyle) == "string" then
          style.nameStyle = merge(style.nameStyle, {font = config.nameStyle})
        end
        style.nameStyle.fontSize = 14
      end
    end
  end
  return style
end

local presentationCache = {}

local function loadPresentation(path)
  if type(path) ~= "string" then return nil end
  if presentationCache[path] ~= nil then return presentationCache[path] or nil end

  local captured
  local previous = BossBarPresentation
  BossBarPresentation = function(update)
    if type(update) == "function" then
      captured = {update = update}
    elseif type(update) == "table" and type(update.update) == "function" then
      captured = update
    end
  end
  local ok, err = pcall(require, path)
  BossBarPresentation = previous
  if not ok then
    presentationCache[path] = false
    sb.logError("[BossBar] loading %s: %s", path, tostring(err))
    return nil
  end
  if not captured then
    presentationCache[path] = false
    sb.logError("[BossBar] presentation did not call BossBarPresentation(update): " .. path)
    return nil
  end
  presentationCache[path] = captured
  return captured
end

-- Compile design coordinates once. Keep the original style intact for presentations.
local function preparePaint(style)
  local design, track = style.barWidth, style.track
  local left, a, b, right
  if track then
    left, a, b, right = track[1] / design, track[2] / design, track[3] / design, track[4] / design
  else
    local gap = clamp(finiteNumber(style.fillGap, 0) / design, 0, 1)
    left, a, b, right = 0, (1 - gap) / 2, (1 + gap) / 2, 1
  end
  -- Both halves share one seam under the overlay, even at one pixel of health.
  local innerLeft, innerRight = a, b
  if style.fillUnderOverlay then
    innerLeft = (a + b) / 2
    innerRight = innerLeft
  end
  local u, v = left, right
  local inset = finiteNumber(style.fillSourceInset)
  if inset then
    u = clamp(inset / design, 0, 1 - math.max(innerLeft - left, right - innerRight))
    v = 1 - u
  end
  return {
    a = a, b = b, leftSpan = a - left, rightSpan = right - b,
    innerLeft = innerLeft, innerRight = innerRight, u = u, v = v,
    mode = tostring(style.fillMode or "left"):lower(),
    anchor = style.fillAnchor and tostring(style.fillAnchor):lower(),
    align = tostring(style.align or "Center"):lower(),
    bottom = tostring(style.anchor or "Top"):lower() == "bottom",
    inset = finiteNumber(style.barInset, 0),
    smoothing = finiteNumber(style.fillSmoothing, 0.1),
    fillTime = math.max(finiteNumber(style.fillTime, 2), 0.001)
  }
end

local function buildIndexes(registry)
  local styles, compiled, pending = registry.styles or {}, {}, {}
  local function resolve(name)
    if compiled[name] then return compiled[name] end
    local spec = styles[name]
    if name == "default" and not spec then spec = empty end
    if type(spec) ~= "table" then error("missing style " .. tostring(name)) end
    if pending[name] then error("inheritance cycle at " .. tostring(name)) end
    pending[name] = true
    local parent = spec.extends and resolve(spec.extends) or defaults
    local style = copy(parent)
    if name == "default" then overlay(style, defaultStyle) end
    overlay(style, spec)
    pending[name], compiled[name] = nil, style
    return style
  end

  local function prepare(record)
    local definition = record.definition
    local ok, style = pcall(resolve, definition.style or "default")
    if not ok then
      sb.logError("[BossBar] %s: %s", record.key, tostring(style))
      pending = {}
      style = merge(defaults, defaultStyle)
    end
    style = merge(style, definition.styleOverrides)
    for _, field in ipairs({"nameStyle", "subtitleStyle"}) do
      if type(style[field]) == "string" then style[field] = {font = style[field]} end
    end
    style.barWidth = math.max(1, finiteNumber(style.barWidth, 360))
    style.barHeight = math.max(1, finiteNumber(style.barHeight, 18))
    local t = style.track
    if t and not (type(t) == "table" and #t == 4 and finiteNumber(t[1], -1) >= 0
        and finiteNumber(t[2]) and finiteNumber(t[3]) and finiteNumber(t[4])
        and t[1] < t[2] and t[2] <= t[3] and t[3] < t[4] and t[4] <= style.barWidth) then
      sb.logError("[BossBar] invalid track for %s", record.key)
      style.track = nil
    end
    for _, field in ipairs({"screenMargin", "nameHeight", "subtitleHeight", "barSpacing"}) do
      style[field] = math.max(0, finiteNumber(style[field], builtinDefaults[field]))
    end
    style.backPaint = parseColor(style.backgroundColor, {18, 20, 26, 255})
    style.fillPaint = parseColor(style.fillColor, red)
    record.style = style
    record.paint = preparePaint(style)
    record.priority = finiteNumber(definition.priority, 0)
    record.presentation = loadPresentation(style.presentation)
  end

  byMonsterType = BossBarDefinitions(registry.bosses or {}, true)
  fallback = {key = "fallback", definition = {style = registry.fallbackStyle}}
  prepare(fallback)
  hasForced = false
  for _, record in pairs(byMonsterType) do
    prepare(record)
    if record.forced then hasForced = true end
  end
  if not next(byMonsterType) then byMonsterType = nil end
end

local function removeAt(index)
  local entry = table.remove(entries, index)
  byId[entry.id] = nil
  if entry.selected then dirty = true end
end

local function clearEntries()
  for index = #entries, 1, -1 do removeAt(index) end
  for index = #visible, 1, -1 do visible[index] = nil end
  nextDiscovery, nextNone = 0, 0
end

local function newEntry(id, record)
  local style = record.style
  return {
    id = id, forced = record.forced, style = style, paint = record.paint,
    presentation = record.presentation,
    ctx = {style = style, data = record.presentation and {} or nil, time = 0, hit = 0},
    fill = 0, trail = 0, trailAlpha = 0, flash = 0,
    images = table.create(0, 4), layerCount = 0, fxCount = 0
  }
end

-- Copy only paint inputs: a presentation may mutate and return the same table.
local changed
local function set(t, key, value)
  if t[key] ~= value then
    t[key] = value
    changed = true
  end
end

-- Keep the simulation continuous; invalidate only when a painted pixel changes.
local function setFill(entry, t, key, value)
  local width = entry.pixelWidth
  local old = t[key]
  if old == value then return end
  t[key] = value
  if not width or not old or old == 0 or value == 0
      or floor(old * width + 0.5) ~= floor(value * width + 0.5) then
    changed = true
  end
end

local function updateLayers(entry, raw, dt, smoothing)
  if not entry.layers then
    entry.layers, entry.layerFills, entry.nextFills = {}, {}, {}
  end
  local count = 0
  local fills, nextFills = entry.layerFills, entry.nextFills
  for index = 1, math.min(#raw, 8) do
    local source = raw[index]
    local target = type(source) == "table" and finiteNumber(source.value)
    if target then
      count = count + 1
      local layer = entry.layers[count]
      if not layer then
        layer = {}
        entry.layers[count] = layer
      end
      local key = source.id ~= nil and tostring(source.id) or index
      target = clamp(target, 0, 1)
      local fill = source.instant and target or smoothToward(fills[key] or 0, target, dt, smoothing)
      nextFills[key] = fill
      setFill(entry, layer, "value", fill)
      set(layer, "image", type(source.image) == "string" and source.image or nil)
      set(layer, "fillMode", source.fillMode)
      set(layer, "fillAnchor", source.fillAnchor)
      set(layer, "aboveOverlay", source.aboveOverlay == true)
      local height = finiteNumber(source.height, 0)
      set(layer, "height", height > 0 and height or nil)
      if not layer.image then
        local color = source.color
        if type(color) == "table" then
          local rgba = layer.rgba or table.create(4)
          layer.rgba = rgba
          for channel = 1, 4 do set(rgba, channel, finiteNumber(color[channel], 255)) end
          layer.color = nil
          set(layer, "paint", rgba)
        elseif color ~= layer.color or not layer.paint or layer.paint == layer.rgba then
          layer.color = color
          set(layer, "paint", parseColor(color, red))
        end
      end
    end
  end
  for key in pairs(fills) do fills[key] = nil end
  entry.layerFills, entry.nextFills = nextFills, fills
  set(entry, "layerCount", count)
end

local function updateEffects(entry, raw)
  if not entry.fx then entry.fx = {} end
  local count = 0
  for index = 1, math.min(#raw, 8) do
    local source = raw[index]
    if type(source) == "table" and type(source.image) == "string" then
      local alpha = math.floor(clamp(finiteNumber(source.alpha, 1), 0, 1) * 255 + 0.5)
      if alpha > 0 then
        count = count + 1
        local fx = entry.fx[count]
        if not fx then
          fx = {color = {255, 255, 255, 255}}
          entry.fx[count] = fx
        end
        set(fx, "image", source.image)
        set(fx, "x", finiteNumber(source.x, 0))
        set(fx, "y", finiteNumber(source.y, 0))
        set(fx, "width", finiteNumber(source.width, entry.style.barWidth))
        set(fx, "height", finiteNumber(source.height, entry.style.barHeight))
        set(fx.color, 4, alpha)
      end
    end
  end
  set(entry, "fxCount", count)
end

local imageKeys <const> = {"background", "underlay", "fill", "overlay"}
local function present(entry, view, dt)
  local ctx, style = entry.ctx, entry.style
  local maximum = finiteNumber(view.maxHealth, 0)
  local ratio = maximum > 0 and clamp(finiteNumber(view.health, 0) / maximum, 0, 1) or 0
  local previous = ctx.ratio
  local reset = ctx.maxHealth ~= maximum or not previous or ratio > previous
  if reset then
    ctx.hit = 0
  elseif ratio < previous then
    ctx.hit = 1
  elseif ctx.hit > 0 then
    ctx.hit = math.max(0, ctx.hit - dt / 0.08)
  end
  ctx.view, ctx.health, ctx.maxHealth, ctx.ratio = view, view.health, maximum, ratio
  ctx.time, ctx.dt, ctx.phase = ctx.time + dt, dt, 0
  local phaseImages = empty
  local phases = style.phases
  if phases then
    for index = 1, #phases do
      local phase = phases[index]
      if ratio <= finiteNumber(phase.belowOrEqual, -1) then
        phaseImages, ctx.phase = phase.images or empty, index
        break
      end
    end
  end
  local state = empty
  if entry.presentation then
    local ok, result = pcall(entry.presentation.update, ctx)
    if not ok then
      sb.logError("[BossBar] %s on entity %s: %s", style.presentation, tostring(entry.id), tostring(result))
      entry.presentation = nil
    elseif type(result) == "table" then
      state = result
    end
  end

  set(entry, "name", view.name or "")
  set(entry, "show", state.show ~= false)
  set(entry, "subtitle", style.showSubtitle ~= false and state.subtitle ~= nil and tostring(state.subtitle) or "")
  -- Config images are immutable. Script overrides may mutate in place.
  local images = state.images
  local dynamic = type(images) == "table" and images ~= phaseImages
  if dynamic or entry.imagePhase ~= phaseImages then
    local base = style.images or empty
    for i = 1, #imageKeys do
      local key = imageKeys[i]
      local override = dynamic and images[key]
      local path = type(override) == "string" and override or phaseImages[key] or base[key]
      set(entry.images, key, path)
    end
    entry.imagePhase = not dynamic and phaseImages
  end
  local smoothing = entry.paint.smoothing
  local target = state.fill == nil and ratio or clamp(finiteNumber(state.fill, ratio), 0, 1)
  local old = entry.fill
  if style.nativeSpecialBar then
    set(entry, "fill", linearToward(old, target, dt, entry.paint.fillTime))
  else
    setFill(entry, entry, "fill", smoothToward(old, target, dt, smoothing))
  end
  if style.damageTrail then
    -- Follow the moving fill rather than holding the last hit's full length.
    -- Consecutive hits keep the same tail; a new health pool starts clean.
    local trail = entry.fill
    if reset or state.resetTrail or target > entry.target then
      ctx.hit = 0
    elseif entry.trail > old or (target < entry.target and ratio < previous) then
      trail = smoothToward(math.max(old, entry.trail), entry.fill, dt, 0.115)
    end
    if trail > entry.fill then
      local gap = trail - entry.fill
      local alpha = floor(110 * gap / (gap + 0.03) + 0.5)
      setFill(entry, entry, "trail", alpha > 0 and trail or entry.fill)
      set(entry, "trailAlpha", alpha)
    else
      entry.trail = entry.fill
      set(entry, "trailAlpha", 0)
    end
    if ctx.hit > 0 or entry.flash > 0 then
      set(entry, "flash", floor(64 * ctx.hit * ctx.hit))
    end
    entry.target = target
  end
  if state.layers or entry.layerCount > 0 then
    updateLayers(entry, type(state.layers) == "table" and state.layers or empty, dt, smoothing)
  end
  if state.fx or entry.fxCount > 0 then
    updateEffects(entry, type(state.fx) == "table" and state.fx or empty)
  end
end

local function updateEntry(entry, dt)
  local ok, view = pcall(world.entityDamageBar, entry.id)
  if not ok or type(view) ~= "table" then return false end
  if view.type ~= "Special" and not (entry.forced and view.type == "None") then return false end
  -- Scripted bars still tick for tags, effects and animations at constant HP.
  if not entry.presentation and entry.fill == entry.ctx.ratio
      and entry.trailAlpha == 0 and entry.flash == 0 and entry.name == (view.name or "")
      and entry.ctx.health == view.health and entry.ctx.maxHealth == view.maxHealth then
    entry.changed = false
    return true
  end
  changed = false
  present(entry, view, dt)
  entry.changed = changed
  return true
end

local function earlier(a, b)
  if a.record.priority ~= b.record.priority then return a.record.priority > b.record.priority end
  if a.distance ~= b.distance then return a.distance < b.distance end
  return a.id < b.id
end

local function collect(barType, newcomers, position)
  local ok, list = pcall(world.damageBarEntities, nil, barType)
  if not ok or type(list) ~= "table" then return newcomers, position end
  for _, candidate in ipairs(list) do
    local id = candidate.id
    if not byId[id] then
      local record
      if byMonsterType then
        local found, kind = pcall(world.monsterType, id)
        if found then record = byMonsterType[kind] end
      end
      if barType == "Special" or (record and record.forced) then
        record = record or fallback
        position = position or player.position()
        local delta = world.distance(candidate.position, position)
        candidate.record = record
        candidate.distance = delta[1] * delta[1] + delta[2] * delta[2]
        newcomers = newcomers or {}
        newcomers[#newcomers + 1] = candidate
      end
    end
  end
  return newcomers, position
end

local function discover(count, dt)
  local newcomers, position = collect("Special")
  if hasForced and clock >= nextNone then
    newcomers = collect("None", newcomers, position)
    nextNone = clock + noneInterval
  end
  if not newcomers then return end
  table.sort(newcomers, earlier)
  for _, candidate in ipairs(newcomers) do
    if count >= maxCount then break end
    local entry = newEntry(candidate.id, candidate.record)
    if updateEntry(entry, dt) then
      entries[#entries + 1] = entry
      byId[entry.id] = entry
      if entry.show then count = count + 1 end
    end
  end
end

local function refreshLayout()
  local nextScreen, nextScale = camera.screenSize(), interface.scale()
  if screen and screen[1] == nextScreen[1] and screen[2] == nextScreen[2] and scale == nextScale then
    return
  end
  screen, scale, dirty = nextScreen, nextScale, true
  local bounds = {math.ceil(screen[1] / scale), math.ceil(screen[2] / scale)}
  pane.setSize(bounds)
  widget.setSize("bossBar", bounds)
end

local function textStyle(style, size)
  if style.paintScale ~= size then
    local function paint(base, defaultSize, color)
      local result = copy(base)
      result.fontSize = math.max(1, math.floor(finiteNumber(base.fontSize, defaultSize) * size))
      result.color = parseColor(base.color, parseColor(color, {255, 255, 255, 255}))
      return result
    end
    style.paintScale = size
    style.namePaint = paint(style.nameStyle, 10, style.nameColor)
    if style.showSubtitle ~= false then
      style.subtitlePaint = paint(style.subtitleStyle, 8, style.subtitleColor)
    end
  end
  return style.namePaint, style.subtitlePaint
end

local function imageSize(path)
  if not path then return nil end
  local cached = imageSizeCache[path]
  if cached ~= nil then return cached end
  local ok, size = pcall(root.imageSize, path)
  if not ok or type(size) ~= "table" or not size[1] or not size[2] then
    sb.logWarn("[BossBar] unavailable image %s: %s", path, tostring(size))
    size = false
  end
  imageSizeCache[path] = size
  return size
end

-- Canvas copies coordinates synchronously. Reuse scratch rectangles for all passes.
local src, dst = {0, 0, 0, 0}, {0, 0, 0, 0}
local white = {255, 255, 255, 255}
local function segment(image, color, u, v, left, right, bottom, height)
  if right <= left then return end
  dst[1], dst[2], dst[3], dst[4] = left, bottom, right, bottom + height
  if image then
    local size = imageSize(image)
    if not size then return end
    src[1], src[3], src[4] = u * size[1], v * size[1], size[2]
    canvas:drawImageRect(image, src, dst, color or white)
  else
    canvas:drawRect(dst, color)
  end
end

local function drawFill(paint, x, bottom, width, height, ratio, image, color, mode, anchor)
  if ratio <= 0 or width <= 0 then return end
  -- Use the same pixel buckets as setFill, including during unrelated FX redraws.
  local pixels = math.max(1, floor(width + 0.5))
  ratio = math.max(1, floor(ratio * pixels + 0.5)) / pixels
  mode = mode and tostring(mode):lower() or paint.mode
  if mode == "outer" then
    local minimum = 1 / width
    local l = math.min(paint.leftSpan, math.max(minimum, paint.leftSpan * ratio))
    local r = math.min(paint.rightSpan, math.max(minimum, paint.rightSpan * ratio))
    segment(image, color, paint.u, paint.u + l + (paint.innerLeft - paint.a),
        x + (paint.a - l) * width, x + paint.innerLeft * width, bottom, height)
    segment(image, color, paint.v - r - (paint.b - paint.innerRight), paint.v,
        x + paint.innerRight * width, x + (paint.b + r) * width, bottom, height)
    return
  end
  anchor = anchor and tostring(anchor):lower() or paint.anchor or mode
  local w = width * ratio
  local offset = anchor == "right" and 1 or anchor == "left" and 0 or 0.5
  x = x + (width - w) * offset
  if mode == "split" then
    segment(image, color, 0, ratio / 2, x, x + w / 2, bottom, height)
    segment(image, color, 1 - ratio / 2, 1, x + w / 2, x + w, bottom, height)
  else
    local u = mode == "right" and 1 - ratio or mode == "center" and (1 - ratio) / 2 or 0
    segment(image, color, u, u + ratio, x, x + w, bottom, height)
  end
end

local trailColor, flash = table.create(4), {255, 255, 255, 255}
local function drawLayers(entry, above, x, bottom, width, height, size)
  for index = 1, entry.layerCount do
    local layer = entry.layers[index]
    if layer.aboveOverlay == above and layer.value > 0 then
      local h = layer.height and math.min(layer.height * size, height) or height
      local color = not layer.image and layer.paint or nil
      drawFill(entry.paint, x, bottom + (height - h) / 2, width, h, layer.value,
          layer.image, color, layer.fillMode or (color and "left"), layer.fillAnchor)
    end
  end
end

local function drawPrimaryBar(entry, x, bottom, size)
  local style, images = entry.style, entry.images
  local width, height = style.barWidth * size, style.barHeight * size
  local inset = math.max(0, entry.paint.inset * size)
  local start, span = x + inset, width - 2 * inset
  entry.pixelWidth = math.max(1, math.floor(span + 0.5))
  local textured = imageSize(images.background) and imageSize(images.fill)
  local fill = textured and images.fill or nil
  segment(textured and images.background, textured and white or style.backPaint,
      0, 1, start, start + span, bottom, height)
  if images.underlay then segment(images.underlay, nil, 0, 1, start, start + span, bottom, height) end
  local paint = textured and white or style.fillPaint
  if entry.trailAlpha > 0 then
    trailColor[1], trailColor[2], trailColor[3] = paint[1], paint[2], paint[3]
    trailColor[4] = math.floor(paint[4] * entry.trailAlpha / 255 + 0.5)
    drawFill(entry.paint, start, bottom, span, height, entry.trail, fill, trailColor)
  end
  drawFill(entry.paint, start, bottom, span, height, entry.fill, fill, paint)
  if entry.flash > 0 then
    if entry.tintSource ~= fill then
      entry.tintSource = fill
      entry.tintFill = fill and fill .. "?fade=fff;0.25"
    end
    flash[4] = fill and entry.flash or math.floor(entry.flash * paint[4] / 1020)
    drawFill(entry.paint, start, bottom, span, height, entry.fill, entry.tintFill, flash)
  end
  drawLayers(entry, false, start, bottom, span, height, size)
  if images.overlay then segment(images.overlay, nil, 0, 1, x, x + width, bottom, height) end
  drawLayers(entry, true, start, bottom, span, height, size)
  for index = 1, entry.fxCount do
    local fx = entry.fx[index]
    segment(fx.image, fx.color, 0, 1, x + fx.x * size, x + (fx.x + fx.width) * size,
        bottom + height - (fx.y + fx.height) * size, fx.height * size)
  end
end

local nativeText = {position = {0, 0}, horizontalAnchor = "mid", verticalAnchor = "bottom"}
local function drawNativeSpecial(entries)
  if #entries == 0 then return 0 end
  local style = entries[1].style
  local images = style.images
  if type(images) ~= "table" or not images.background or not images.fill then return 0 end
  local background = imageSize(images.background)
  local fill = imageSize(images.fill)
  if not background or not fill then return 0 end

  local backgroundOffset = style.backgroundOffset or {-background[1] * 0.5, 20}
  local fillOffset = style.fillOffset or {backgroundOffset[1] + 3, backgroundOffset[2] + 3}
  local nameOffset = style.nameOffset or {0, 30}
  local spacing = finiteNumber(style.multibarSpacing, -backgroundOffset[1] * 2) * scale
  if spacing <= 0 then spacing = background[1] * scale end
  local count = #entries
  local total = spacing * count
  local edge = finiteNumber(style.multibarScreenEdgeOffset, 20) * scale
  local maximum = math.max(1, math.min(total, screen[1] - edge))
  local hScale = maximum / total
  local allOffset = -spacing * 0.5 * (count - 1)
  local center = screen[1] * 0.5
  local fillWidth = finiteNumber(style.fillWidth, background[1] - 6)
  local namePaint = textStyle(style, scale)

  for index, entry in ipairs(entries) do
    local x = center + (allOffset + spacing * (index - 1)) * hScale
    local backgroundX = x + backgroundOffset[1] * scale * hScale
    local backgroundY = backgroundOffset[2] * scale
    local backgroundWidth = background[1] * scale * hScale
    local backgroundHeight = background[2] * scale
    segment(images.background, nil, 0, 1, backgroundX, backgroundX + backgroundWidth, backgroundY, backgroundHeight)

    local fillX = x + fillOffset[1] * scale * hScale
    local fillY = fillOffset[2] * scale
    local fillHeight = fill[2] * scale
    local fillVisibleWidth = fillWidth * clamp(entry.fill, 0, 1) * scale * hScale
    if fillVisibleWidth > 0 then
      segment(images.fill, nil, 0, 1, fillX, fillX + fillVisibleWidth, fillY, fillHeight)
    end

    nativeText.position[1], nativeText.position[2] = x + nameOffset[1] * scale * hScale, nameOffset[2] * scale
    canvas:drawText(entry.name, nativeText, namePaint)
  end

  return math.max(backgroundOffset[2] + background[2], fillOffset[2] + fill[2],
      nameOffset[2] + finiteNumber(style.nameStyle and style.nameStyle.fontSize, 18)) * scale
      + 8 * scale
end

local textPosition = {position = {0, 0}, horizontalAnchor = "mid", verticalAnchor = "top"}
local function drawCustom(nativeHeight)
  local total, count, margin, gaps = 0, 0, 0, 0
  for _, entry in ipairs(visible) do
    if nativeHeight == 0 or not entry.style.nativeSpecialBar then
      local style = entry.style
      count = count + 1
      entry.block = style.nameHeight + style.barHeight + (entry.subtitle ~= "" and style.subtitleHeight or 0)
      total = total + entry.block
      gaps = gaps + style.barSpacing
      margin = math.max(margin, style.screenMargin * scale)
    end
  end
  if count == 0 then return end
  local compact = count == 1 and 1 or count == 2 and 0.86 or 0.7
  local spacing = count == 1 and 0 or count == 2 and 0.5 or 0.25
  local height = math.max(1, screen[2] - nativeHeight)
  margin = math.min(margin, height * 0.2)
  local budget = height - margin * 2
  if count > 1 then budget = math.min(budget, height * 0.48) end
  local groupScale = math.min(scale * compact, budget / (total + gaps * spacing))
  local top, bottom = screen[2], nativeHeight
  for _, entry in ipairs(visible) do
    local style = entry.style
    if nativeHeight == 0 or not style.nativeSpecialBar then
      local edge = math.min(style.screenMargin * scale, screen[1] * 0.2)
      local size = math.min(groupScale, (screen[1] - 2 * edge) / style.barWidth)
      local width, h = style.barWidth * size, entry.block * size
      local align = entry.paint.align
      local x = align == "left" and edge or align == "right" and screen[1] - edge - width
          or (screen[1] - width) / 2
      local y
      local pad = math.min(margin, style.screenMargin * scale)
      local gap = style.barSpacing * spacing * size
      if entry.paint.bottom then
        y = math.max(bottom, nativeHeight + pad)
        bottom = y + h + gap
      else
        y = math.min(top, screen[2] - pad) - h
        top = y - gap
      end
      local name, subtitle = textStyle(style, size)
      textPosition.position[1], textPosition.position[2] = x + width / 2, y + h
      canvas:drawText(entry.name, textPosition, name)
      if entry.subtitle ~= "" then
        textPosition.position[2] = y + h - style.nameHeight * size
        canvas:drawText(entry.subtitle, textPosition, subtitle)
      end
      drawPrimaryBar(entry, x, y, size)
    end
  end
end

function init()
  canvas = widget.bindCanvas("bossBar")
  pane.setScissoringEnabled(false)
  widget.setScissoringEnabled("bossBar", false)

  local ok, loaded = pcall(root.assetJson, "/interface/bossbar/registry.config")
  if not ok or type(loaded) ~= "table" then
    sb.logError("[BossBar] failed to load /interface/bossbar/registry.config; using built-in defaults")
    loaded = {}
  end
  defaultStyle = loadDefaultStyle()
  defaults = merge(builtinDefaults, loaded.defaults)
  buildIndexes(loaded)
  maxCount = math.max(1, math.floor(finiteNumber(defaults.maxCount, 3)))
  discoveryInterval = math.max(0.05, finiteNumber(defaults.discoveryInterval, 0.2))
  noneInterval = math.max(discoveryInterval, finiteNumber(defaults.noneInterval, 1))
  entries, byId, visible, nativeEntries = {}, {}, {}, {}
  imageSizeCache = {}
  clock, nextDiscovery, nextNone = 0, 0, 0
  screen, scale, dirty = nil, nil, true
  refreshLayout()
  sb.logInfo("[BossBar] framework loaded")
end

function update(dt)
  dt = math.max(0, finiteNumber(dt, 0))
  clock = clock + dt
  if #entries == 0 and clock < nextDiscovery then return end
  if not interface.session().inWorld or not player.inWorld() then
    if #entries > 0 then clearEntries() end
    return
  end

  local count = 0
  for index = #entries, 1, -1 do
    local entry = entries[index]
    if not updateEntry(entry, dt) then
      removeAt(index)
    elseif entry.show then
      count = count + 1
    end
  end
  if count < maxCount and clock >= nextDiscovery then
    discover(count, dt)
    nextDiscovery = clock + discoveryInterval
  end
  count = 0
  for _, entry in ipairs(entries) do
    entry.selected = entry.show and count < maxCount
    if entry.selected then
      count = count + 1
      if entry.changed or visible[count] ~= entry then dirty = true end
      visible[count] = entry
    end
  end
  for index = #visible, count + 1, -1 do
    visible[index], dirty = nil, true
  end
end

function render()
  -- The next visible bar refreshes the layout before its first draw.
  if #visible == 0 and not dirty then return end
  refreshLayout()
  if not dirty then return end
  dirty = false
  canvas:clear()
  local count = 0
  for _, entry in ipairs(visible) do
    if entry.style.nativeSpecialBar then
      count = count + 1
      nativeEntries[count] = entry
    end
  end
  for index = #nativeEntries, count + 1, -1 do nativeEntries[index] = nil end
  if #visible > 0 and interface.session().inWorld then drawCustom(drawNativeSpecial(nativeEntries)) end
end

function uninit()
  clearEntries()
  if canvas then canvas:clear() end
  canvas = nil
end
