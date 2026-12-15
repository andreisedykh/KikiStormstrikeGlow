local _, class = UnitClass("player")
if class ~= "SHAMAN" then return end

local spell = 17364
local bars = {"Action", "MultiBarBottomLeft", "MultiBarBottomRight",
    "MultiBarLeft", "MultiBarRight", "MultiBar5", "MultiBar6", "MultiBar7"}
local alerts, active = {}, {}
local events = CreateFrame("Frame")
local fighting, waiting, glowing, timer, deadline

local function readable(v)
    return not issecretvalue or not issecretvalue(v)
end

local function matches(slot)
    if not readable(slot) or not slot or slot <= 0 then return false end
    local kind, id, sub, actual = GetActionInfo(slot)
    if not readable(kind) or not readable(id) then return false end
    if kind == "spell" then
        return id == spell or (readable(actual) and actual == spell)
    end
    if kind == "macro" and readable(sub) then
        if sub == "spell" then return id == spell end
        if id and GetMacroSpell then
            local resolved = GetMacroSpell(id)
            return readable(resolved) and resolved == spell
        end
    end
    return false
end

-- Keep our own frame and animation separate from Blizzard's proc glow.
local function animate(f)
    f.ProcStartAnim:Play()
end

local function display(b, f, ready)
    f.ready = ready
    if not ready or not b:IsVisible() then
        f:Hide()
        return
    end
    local scale = b:GetEffectiveScale() / UIParent:GetEffectiveScale()
    f:SetSize(b:GetWidth() * scale * 1.45, b:GetHeight() * scale * 1.45)
    f:SetAlpha(b:GetEffectiveAlpha() / math.max(0.001, UIParent:GetEffectiveAlpha()))
    f:SetFrameStrata(b:GetFrameStrata())
    f:SetFrameLevel(b:GetFrameLevel() + 6)
    f:Show()
end

local function makeAlert(b)
    local f = CreateFrame("Frame", nil, UIParent)
    f:Hide()
    f:EnableMouse(false)
    f:SetPoint("CENTER", b, "CENTER")
    local border = f:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints()
    border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    border:SetBlendMode("ADD")
    border:SetVertexColor(1, 0.75, 0.1)

    local ok, a = pcall(CreateFrame, "Frame", nil, f, "ActionButtonSpellAlertTemplate")
    if ok and a and a.ProcStartAnim and a.ProcLoop then
        a:EnableMouse(false)
        a:SetAllPoints(f)
        if a.ProcAltGlow then a.ProcAltGlow:Hide() end
        a:SetScript("OnShow", function(self)
            if not pcall(animate, self) then
                self:Hide()
                border:Show()
            end
        end)
        a:SetScript("OnHide", function(self)
            self.ProcStartAnim:Stop()
            self.ProcLoop:Stop()
        end)
        border:Hide()
        a:Show()
    elseif ok and a then
        a:Hide()
    end
    b:HookScript("OnHide", function() f:Hide() end)
    b:HookScript("OnShow", function()
        if active[b] and f.ready then pcall(display, b, f, true) end
    end)
    return f
end

local function inspect(b)
    if b:IsForbidden() then return end
    local slot = b.action
    if not readable(slot) then return end
    if not slot then slot = tonumber(b:GetAttribute("action")) end
    if type(slot) == "number" and matches(slot) then
        alerts[b] = alerts[b] or makeAlert(b)
        active[b] = true
    end
end

local function scan()
    wipe(active)
    for _, prefix in ipairs(bars) do
        for i = 1, 12 do
            local b = _G[prefix .. "Button" .. i]
            if b then pcall(inspect, b) end
        end
    end
    for b, f in pairs(alerts) do
        if not active[b] then
            f.ready = false
            f:Hide()
        end
    end
end

-- A missing combat value means unknown, not "ready".
local function cooldown(event)
    local cd = C_Spell.GetSpellCooldown(spell)
    if not cd then return end
    if readable(cd.isEnabled) and cd.isEnabled == false then return end
    if readable(cd.isActive) and cd.isActive == false then return true end
    if readable(cd.duration) and readable(cd.startTime)
        and type(cd.duration) == "number" and type(cd.startTime) == "number" then
        local finish = cd.startTime + cd.duration
        if cd.duration <= 1.51 or finish <= GetTime() then return true end
        return false, finish
    end
    if C_Spell.GetSpellCooldownDuration then
        local d = C_Spell.GetSpellCooldownDuration(spell, true)
        if d and d.IsZero then
            local zero = d:IsZero()
            if readable(zero) and type(zero) == "boolean" then return zero end
        end
    end
    if event == "SPELL_UPDATE_COOLDOWN" and readable(cd.isOnGCD)
        and type(cd.isOnGCD) == "boolean" and readable(cd.isActive) and cd.isActive then
        return cd.isOnGCD
    end
end

local function cancel()
    if timer then timer:Cancel() end
    timer, deadline = nil, nil
end

local function paint(show)
    glowing = show
    for b in pairs(active) do
        local f = alerts[b]
        if not pcall(display, b, f, show) then
            f.ready = false
            f:Hide()
        end
    end
end

local function hide()
    timer = nil
    paint(false)
end

local base, castAt
local function readBase()
    if not GetSpellBaseCooldown then return end
    local ok, value = pcall(GetSpellBaseCooldown, spell)
    if ok and readable(value) and type(value) == "number" then
        if value >= 500 then value = value / 1000 end
        if value > 1.51 then base = value end
    end
end

local function flash()
    if not fighting or not waiting then return end
    waiting, castAt = false, nil
    cancel()
    paint(true)
    timer = C_Timer.NewTimer(3, hide)
end

local schedule
local function expired()
    timer, deadline = nil, nil
    if not fighting or not waiting then return end
    local ok, ready, finish = pcall(cooldown, "expiry")
    -- Only a known later deadline can extend the timer. Masked seconds
    -- must not swallow the notification when the client sends no event.
    if ok and finish and finish > GetTime() then
        schedule(finish)
    elseif not ok or ready ~= false then
        flash()
    end
end

schedule = function(finish)
    if not finish or finish == deadline then return end
    cancel()
    deadline = finish
    timer = C_Timer.NewTimer(math.max(0.03, finish - GetTime() + 0.05), expired)
end

local function refresh(event)
    local ok, ready, finish = pcall(cooldown, event)
    if not ok or ready == nil then return end
    if ready then
        if castAt and GetTime() - castAt < 0.15 then return end
        flash()
    else
        if glowing then cancel() paint(false) end
        waiting = true
        castAt = nil
        if finish then
            schedule(finish)
        elseif not deadline and base then
            schedule(GetTime() + base)
        end
    end
end

events:SetScript("OnEvent", function(_, event, unit, cast, id)
    if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
        cancel()
        fighting, waiting, castAt = false, false, nil
        readBase()
        paint(false)
        if event == "PLAYER_REGEN_ENABLED" then return end
        if not UnitAffectingCombat("player") then scan() return end
    end
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_ENTERING_WORLD" then
        fighting = true
        scan()
        refresh(event)
    elseif not fighting then
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if readable(id) and id == spell then
            if glowing then cancel() paint(false) end
            waiting, castAt = true, GetTime()
            if not base then readBase() end
            if base and not deadline then schedule(castAt + base) end
            local ok, _, finish = pcall(cooldown, event)
            if ok and finish then schedule(finish) end
        end
    elseif event == "SPELL_UPDATE_COOLDOWN" or event == "ACTIONBAR_UPDATE_COOLDOWN" then
        refresh(event)
    else
        scan()
        if glowing then paint(true) end
    end
end)
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
for _, event in ipairs({"PLAYER_ENTERING_WORLD", "ACTIONBAR_SLOT_CHANGED",
    "ACTIONBAR_PAGE_CHANGED", "UPDATE_MACROS", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED",
    "PLAYER_REGEN_DISABLED", "UI_SCALE_CHANGED", "SPELL_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_COOLDOWN"}) do
    events:RegisterEvent(event)
end
