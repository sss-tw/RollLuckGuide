local ADDON_NAME = "RollLuckGuide"
local TOTAL_ROLLS = 10000
local SUMMARY_INTERVAL = 100
local BATCH_SIZE = 100
local MAX_SINGLE_ROLLS = 500
local ROLL_MIN, ROLL_MAX = 1, 100
local DEFAULT_THRESHOLD = 55
local DEFAULT_STREAK = 2

local state = {
    active = false,
    mode = "luck",
    sum = 0,
    minRoll = ROLL_MAX,
    maxRoll = ROLL_MIN,
    playerName = nil,
    playerFullName = nil,
    debugRemaining = 0,
    chunkSum = 0,
    chunkCount = 0,
    chunkIndex = 0,
    threshold = DEFAULT_THRESHOLD,
    streakTarget = DEFAULT_STREAK,
    streakCount = 0,
    currentStreak = 0,
    stopRequested = false,
    stopReason = nil,
    rollsDone = 0,
    luckyAverages = {},
    batchPending = 0,
    batchActive = false,
    luckySummaryText = nil,
    triggerValues = {},
}

local function buildRollPattern()
    local pattern = RANDOM_ROLL_RESULT
    pattern = string.gsub(pattern, "([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    pattern = string.gsub(pattern, "%%s", "(.+)")
    pattern = string.gsub(pattern, "%%d", "(%%d+)")
    return "^" .. pattern .. "$"
end

local ROLL_PATTERN = buildRollPattern()
local listener = CreateFrame("Frame")

local function capture(message, pattern)
    local _, _, a, b, c, d = string.find(message, pattern)
    return a, b, c, d
end

local function tryMatchRoll(message)
    if not message then
        return
    end

    local rollPlayer, rollValue, minRange, maxRange = capture(message, ROLL_PATTERN)
    if rollPlayer then
        return rollPlayer, rollValue, minRange, maxRange
    end

    rollPlayer, rollValue, minRange, maxRange =
        capture(message, "^%s*(.-)%s*掷出%s*(%d+)%s*[（(]%s*(%d+)%s*%-%s*(%d+)%s*[)）]")
    if rollPlayer then
        return rollPlayer, rollValue, minRange, maxRange
    end

    return capture(message, "^%s*(.+)%srolls%s(%d+)%s%((%d+)%-(%d+)%)")
end

local function resetState()
    state.active = false
    state.mode = "luck"
    state.sum = 0
    state.minRoll = ROLL_MAX
    state.maxRoll = ROLL_MIN
    state.playerName = nil
    state.playerFullName = nil
    state.debugRemaining = 0
    state.chunkSum = 0
    state.chunkCount = 0
    state.chunkIndex = 0
    state.threshold = DEFAULT_THRESHOLD
    state.streakTarget = DEFAULT_STREAK
    state.streakCount = 0
    state.currentStreak = 0
    state.stopRequested = false
    state.stopReason = nil
    state.rollsDone = 0
    state.luckyAverages = {}
    state.batchPending = 0
    state.batchActive = false
    state.luckySummaryText = nil
    state.triggerValues = {}
end

local function sendBatch()
    if not state.active or state.stopRequested then
        return
    end

    if state.rollsDone >= TOTAL_ROLLS then
        return
    end

    local remaining = TOTAL_ROLLS - state.rollsDone
    local batchCount = math.min(BATCH_SIZE, remaining)
    
    state.batchActive = true
    state.batchPending = batchCount

    for i = 1, batchCount do
        RandomRoll(ROLL_MIN, ROLL_MAX)
    end
end

local function summarizeChunk(isPartial)
    if state.chunkCount == 0 then
        return
    end

    state.chunkIndex = state.chunkIndex + 1
    local chunkAvg = state.chunkSum / state.chunkCount
    DEFAULT_CHAT_FRAME:AddMessage(string.format(
        "|cff33aaffRollLuckGuide|r 第 %d 组 (%d 次) 平均值 %.2f",
        state.chunkIndex, state.chunkCount, chunkAvg))

    if not isPartial and state.chunkCount == SUMMARY_INTERVAL then
        if chunkAvg >= state.threshold then
            state.streakCount = state.streakCount + 1
            state.luckyAverages[state.streakCount] = chunkAvg
            if state.streakCount >= state.streakTarget and not state.stopRequested then
                state.stopRequested = true
                state.stopReason = string.format("平均值连续 %d 次 ≥ %d", state.streakCount, state.threshold)
                local parts = {}
                for i = 1, state.streakCount do
                    local avg = state.luckyAverages[i]
                    if avg then
                        local nextIndex = table.getn(parts) + 1
                        parts[nextIndex] = string.format("%.2f", avg)
                    end
                end
                local summary = table.concat(parts, "，")
                state.luckySummaryText = string.format("|cff66ff66RollLuckGuide|r 你现在很幸运！最新的 %d00 次平均值为 %s ，你的下一次 roll 点必将战无不胜！",
                    state.streakCount, summary)
            end
        else
            state.streakCount = 0
            state.luckyAverages = {}
            state.luckySummaryText = nil
        end
    end

    state.chunkSum = 0
    state.chunkCount = 0
end

local function finishSimulation()
    if not state.active then
        return
    end

    state.active = false
    listener:UnregisterAllEvents()
    summarizeChunk(true)

    local totalRolls = state.rollsDone
    local sum = state.sum
    local minRoll = state.minRoll
    local maxRoll = state.maxRoll
    local stopReason = state.stopReason
    local streakCount = state.streakCount
    local luckySummaryText = state.luckySummaryText
    local mode = state.mode
    local currentStreak = state.currentStreak
    local threshold = state.threshold
    local triggerValues = {}
    for k, v in pairs(state.triggerValues) do
        triggerValues[k] = v
    end
    state.active = false
    state.batchActive = false
    resetState()

    if totalRolls == 0 then
        return
    end

    local average = sum / totalRolls
    local message = string.format("|cff33aaffRollLuckGuide|r 共 roll %d 次 [1-%d] -> 平均值 %.2f (最低 %d / 最高 %d)",
        totalRolls, ROLL_MAX, average, minRoll, maxRoll)
    DEFAULT_CHAT_FRAME:AddMessage(message)
    
    if mode == "up" and stopReason and table.getn(triggerValues) > 0 then
        local parts = {}
        for i = 1, table.getn(triggerValues) do
            if triggerValues[i] then
                parts[table.getn(parts) + 1] = tostring(triggerValues[i])
            end
        end
        local valuesStr = table.concat(parts, "，")
        local luckyMsg = string.format("|cff66ff66RollLuckGuide|r 你现在很幸运！连续 %d 次超过 %d，点数为：%s，你的下一次 roll 点必将战无不胜！",
            currentStreak, threshold, valuesStr)
        DEFAULT_CHAT_FRAME:AddMessage(luckyMsg)
    elseif mode == "down" and stopReason and table.getn(triggerValues) > 0 then
        local parts = {}
        for i = 1, table.getn(triggerValues) do
            if triggerValues[i] then
                parts[table.getn(parts) + 1] = tostring(triggerValues[i])
            end
        end
        local valuesStr = table.concat(parts, "，")
        local luckyMsg = string.format("|cff66ff66RollLuckGuide|r 你现在很幸运！连续 %d 次低于 %d，点数为：%s，你的下一次 roll 点必将战无不胜！",
            currentStreak, threshold, valuesStr)
        DEFAULT_CHAT_FRAME:AddMessage(luckyMsg)
    elseif luckySummaryText then
        DEFAULT_CHAT_FRAME:AddMessage(luckySummaryText)
    elseif stopReason then
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ff66RollLuckGuide|r 提前结束: " .. stopReason)
    end
end

listener:SetScript("OnEvent", function(_, event)
    if not state.active then
        return
    end

    local message = arg1
    if not message then
        if state.debugRemaining > 0 then
            DEFAULT_CHAT_FRAME:AddMessage(string.format("|cffffaa00RollLuckGuide|r 空消息(%s)", tostring(event)))
            state.debugRemaining = state.debugRemaining - 1
        end
        return
    end

    local rollPlayer, rollValue, minRange, maxRange = tryMatchRoll(message)
    if not rollPlayer then
        if state.debugRemaining > 0 then
            DEFAULT_CHAT_FRAME:AddMessage(string.format("|cffffaa00RollLuckGuide|r 未匹配(%s): %s",
                tostring(event), tostring(message)))
            state.debugRemaining = state.debugRemaining - 1
        end
        return
    end

    if rollPlayer ~= state.playerName and rollPlayer ~= state.playerFullName then
        return
    end

    if tonumber(minRange) ~= ROLL_MIN or tonumber(maxRange) ~= ROLL_MAX then
        return
    end

    local rollNumber = tonumber(rollValue)
    if not rollNumber then
        return
    end

    state.rollsDone = state.rollsDone + 1
    if state.batchPending > 0 then
        state.batchPending = state.batchPending - 1
    end
    state.sum = state.sum + rollNumber
    if rollNumber < state.minRoll then
        state.minRoll = rollNumber
    end
    if rollNumber > state.maxRoll then
        state.maxRoll = rollNumber
    end

    if state.mode == "up" then
        if rollNumber > state.threshold then
            state.currentStreak = state.currentStreak + 1
            if state.currentStreak <= state.streakTarget then
                state.triggerValues[state.currentStreak] = rollNumber
            end
            if state.currentStreak >= state.streakTarget and not state.stopRequested then
                state.stopRequested = true
                state.stopReason = string.format("连续 %d 次超过 %d", state.currentStreak, state.threshold)
            end
        else
            state.currentStreak = 0
            state.triggerValues = {}
        end
    elseif state.mode == "down" then
        if rollNumber < state.threshold then
            state.currentStreak = state.currentStreak + 1
            if state.currentStreak <= state.streakTarget then
                state.triggerValues[state.currentStreak] = rollNumber
            end
            if state.currentStreak >= state.streakTarget and not state.stopRequested then
                state.stopRequested = true
                state.stopReason = string.format("连续 %d 次低于 %d", state.currentStreak, state.threshold)
            end
        else
            state.currentStreak = 0
            state.triggerValues = {}
        end
    else
        state.chunkSum = state.chunkSum + rollNumber
        state.chunkCount = state.chunkCount + 1

        if state.chunkCount >= SUMMARY_INTERVAL then
            summarizeChunk(false)
        end
    end

    if state.mode == "luck" then
        if state.batchPending == 0 and state.batchActive then
            state.batchActive = false
            if state.stopRequested or state.rollsDone >= TOTAL_ROLLS then
                finishSimulation()
            else
                sendBatch()
            end
        elseif state.stopRequested and state.batchPending == 0 then
            finishSimulation()
        elseif state.rollsDone >= TOTAL_ROLLS and state.batchPending == 0 then
            finishSimulation()
        end
    else
        if state.stopRequested or state.rollsDone >= MAX_SINGLE_ROLLS then
            finishSimulation()
        else
            RandomRoll(ROLL_MIN, ROLL_MAX)
        end
    end
end)

local function parseArgs(msg)
    local threshold = DEFAULT_THRESHOLD
    local streak = DEFAULT_STREAK

    if msg and msg ~= "" then
        local index = 0
        for token in string.gfind(msg, "%S+") do
            index = index + 1
            if index == 1 then
                threshold = tonumber(token) or threshold
            elseif index == 2 then
                streak = tonumber(token) or streak
                break
            end
        end
    end

    threshold = math.max(ROLL_MIN, math.min(ROLL_MAX, threshold))
    streak = math.max(1, streak)
    return threshold, streak
end

local function beginSimulation(msg)
    if state.active then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff5555RollLuckGuide|r 正在进行 roll，稍候再试。")
        return
    end

    resetState()
    state.active = true
    state.threshold, state.streakTarget = parseArgs(msg)
    local playerName, playerRealm = UnitName("player")
    state.playerName = playerName
    if playerRealm and playerRealm ~= "" then
        state.playerFullName = playerName .. "-" .. playerRealm
    end

    state.debugRemaining = 10
    listener:RegisterEvent("CHAT_MSG_SYSTEM")
    listener:RegisterEvent("CHAT_MSG_SAY")
    listener:RegisterEvent("CHAT_MSG_YELL")

    sendBatch()
end

local function beginSingleRollSimulation(msg, mode)
    if state.active then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff5555RollLuckGuide|r 正在进行 roll，稍候再试。")
        return
    end

    resetState()
    state.active = true
    state.mode = mode
    state.threshold, state.streakTarget = parseArgs(msg)
    local playerName, playerRealm = UnitName("player")
    state.playerName = playerName
    if playerRealm and playerRealm ~= "" then
        state.playerFullName = playerName .. "-" .. playerRealm
    end

    state.debugRemaining = 10
    listener:RegisterEvent("CHAT_MSG_SYSTEM")
    listener:RegisterEvent("CHAT_MSG_SAY")
    listener:RegisterEvent("CHAT_MSG_YELL")

    RandomRoll(ROLL_MIN, ROLL_MAX)
end

SLASH_ROLLLUCKGUIDE1 = "/rollluck"
SLASH_ROLLLUCKGUIDE2 = "/rollguide"
SLASH_ROLLLUCKGUIDE3 = "/luckguide"
SlashCmdList["ROLLLUCKGUIDE"] = function(msg)
    beginSimulation(msg)
end

SLASH_ROLLUP1 = "/rollup"
SlashCmdList["ROLLUP"] = function(msg)
    beginSingleRollSimulation(msg, "up")
end

SLASH_ROLLDOWN1 = "/rolldown"
SlashCmdList["ROLLDOWN"] = function(msg)
    beginSingleRollSimulation(msg, "down")
end
