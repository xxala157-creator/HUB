-- Blox Fruits: Fruit Finder (Delta)
-- ESP ผล + ระยะ + แจ้งเตือน + ปุ่มบินไปเก็บ + เวลาผลเกิด

local CONFIG = {
    FlySpeed = 250,            -- studs/วินาที ถ้าโดนดึงกลับให้ลดลง
    CruiseHeight = 60,         -- บินสูงกว่าจุดเริ่ม/ผล กันตกน้ำ
    WeekdaySeconds = 60 * 60,  -- วันธรรมดา
    WeekendSeconds = 45 * 60,  -- เสาร์-อาทิตย์ (นับตาม UTC)
    DespawnSeconds = 20 * 60,  -- ผลหายถ้าไม่มีใครเก็บ
}

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.FruitFinderStop then env.FruitFinderStop() end

local running, flying = true, false
local fruits = {}          -- [object] = {part, highlight, board, label, seenAt, live}
local connections = {}
local collided = {}        -- ชิ้นส่วนที่ปิดการชนไว้
local lastSpawn = nil      -- เวลา (os.clock) ที่เห็นผลเกิดสดๆ ครั้งล่าสุด

local gui = Instance.new("ScreenGui")
gui.Name = "FruitFinder"
gui.ResetOnSpawn = false
gui.DisplayOrder = 999
gui.Parent = (gethui and gethui()) or CoreGui

local function makeButton(y, width, color)
    local b = Instance.new("TextButton")
    b.AnchorPoint = Vector2.new(0.5, 0)
    b.Position = UDim2.new(0.5, 0, 0, y)
    b.Size = UDim2.fromOffset(width, 34)
    b.BackgroundColor3 = color
    b.BackgroundTransparency = 0.15
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.Parent = gui
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 10)
    return b
end

local timeButton = makeButton(4, 260, Color3.fromRGB(25, 25, 35))
local goButton = makeButton(42, 260, Color3.fromRGB(230, 130, 20))
goButton.Visible = false

local function notify(title, text)
    pcall(function()
        StarterGui:SetCore("SendNotification", { Title = title, Text = text, Duration = 8 })
    end)
end

local function rootPart()
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return nil end
    return char:FindFirstChild("HumanoidRootPart")
end

-- ถ้าเกมอัปเดตแล้วหาผลไม่เจอ แก้ฟังก์ชันนี้ที่เดียว
local function fruitPart(obj)
    if not (obj:IsA("Tool") or obj:IsA("Model")) then return nil end
    if not obj.Name:find("Fruit") then return nil end
    if obj:FindFirstChildOfClass("Humanoid") then return nil end
    return obj:FindFirstChild("Handle") or obj:FindFirstChildWhichIsA("BasePart", true)
end

local function removeFruit(obj)
    local data = fruits[obj]
    if not data then return end
    data.highlight:Destroy()
    data.board:Destroy()
    fruits[obj] = nil
end

local function addFruit(obj, live)
    if fruits[obj] then return end
    local part = fruitPart(obj)
    if not part then return end

    local hl = Instance.new("Highlight")
    hl.Adornee = part
    hl.FillColor = Color3.fromRGB(255, 200, 0)
    hl.OutlineColor = Color3.new(1, 1, 1)
    hl.FillTransparency = 0.2
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Parent = gui

    local board = Instance.new("BillboardGui")
    board.Adornee = part
    board.AlwaysOnTop = true
    board.Size = UDim2.fromOffset(200, 40)
    board.StudsOffset = Vector3.new(0, 3, 0)
    board.Parent = gui

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.TextColor3 = Color3.fromRGB(255, 225, 60)
    label.TextStrokeTransparency = 0
    label.Font = Enum.Font.GothamBold
    label.TextSize = 14
    label.Parent = board

    fruits[obj] = { part = part, highlight = hl, board = board, label = label,
                    seenAt = os.clock(), live = live }
    if live then lastSpawn = os.clock() end
    notify("🍎 เจอผลแล้ว!", obj.Name)
end

local function distanceTo(part)
    local root = rootPart()
    return root and (root.Position - part.Position).Magnitude or math.huge
end

local function nearestFruit()
    local best, bestDist = nil, math.huge
    for obj, data in pairs(fruits) do
        if not data.part.Parent or obj.Parent ~= workspace then
            removeFruit(obj)
        else
            local d = distanceTo(data.part)
            if not best or d < bestDist then best, bestDist = obj, d end
        end
    end
    return best, bestDist
end

local function setNoclip(on)
    if on then
        local char = player.Character
        if not char then return end
        for _, p in ipairs(char:GetDescendants()) do
            if p:IsA("BasePart") and p.CanCollide then
                collided[p] = true
                p.CanCollide = false
            end
        end
    else
        for p in pairs(collided) do
            if p.Parent then p.CanCollide = true end
        end
        table.clear(collided)
    end
end

local function flyTo(obj)
    local data = fruits[obj]
    local start = rootPart()
    if not data or not start then return end
    flying = true
    local cruiseY = math.max(start.Position.Y, data.part.Position.Y) + CONFIG.CruiseHeight

    while running and flying and obj.Parent == workspace and data.part.Parent do
        local dt = RunService.Heartbeat:Wait()
        local root = rootPart()
        if not root then break end

        local goal = data.part.Position
        local flat = Vector3.new(goal.X - root.Position.X, 0, goal.Z - root.Position.Z).Magnitude
        if flat > 15 then goal = Vector3.new(goal.X, cruiseY, goal.Z) end

        local offset = goal - root.Position
        root.AssemblyLinearVelocity = Vector3.zero
        if flat <= 15 and offset.Magnitude < 4 then
            root.CFrame = CFrame.new(data.part.Position)
            if firetouchinterest then
                firetouchinterest(root, data.part, 0)
                firetouchinterest(root, data.part, 1)
            end
            task.wait(0.3)
            break
        end
        local step = math.min(CONFIG.FlySpeed * dt, offset.Magnitude)
        if step > 0 then
            root.CFrame = CFrame.new(root.Position + offset.Unit * step)
        end
    end

    flying = false
    setNoclip(false)
end

goButton.Activated:Connect(function()
    if flying then
        flying = false
        return
    end
    local obj = nearestFruit()
    if obj then task.spawn(flyTo, obj) end
end)

local function format(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%02d:%02d", seconds // 60, seconds % 60)
end

local function spawnInterval()
    local day = os.date("!*t").wday  -- 1 = อาทิตย์, 7 = เสาร์
    return (day == 1 or day == 7) and CONFIG.WeekendSeconds or CONFIG.WeekdaySeconds
end

local function timeText()
    local interval = spawnInterval()
    if lastSpawn then
        local left = interval - (os.clock() - lastSpawn) % interval
        return "⏱ ผลรอบหน้า " .. format(left)
    end
    -- ยังไม่เคยเห็นผลเกิด: ประมาณจากอายุเซิร์ฟ
    local left = interval - workspace.DistributedGameTime % interval
    return "⏱ ผลเกิดใน ~" .. format(left) .. " (ประมาณ)"
end

table.insert(connections, workspace.ChildAdded:Connect(function(obj)
    task.wait(0.5)  -- รอให้ Handle โหลด
    if running and obj.Parent == workspace then addFruit(obj, true) end
end))
table.insert(connections, workspace.ChildRemoved:Connect(removeFruit))
table.insert(connections, RunService.Stepped:Connect(function()
    if flying then setNoclip(true) end
end))

env.FruitFinderStop = function()
    running, flying = false, false
    setNoclip(false)
    for _, c in ipairs(connections) do c:Disconnect() end
    gui:Destroy()
end

for _, obj in ipairs(workspace:GetChildren()) do
    addFruit(obj, false)
end

task.spawn(function()
    while running do
        for _, data in pairs(fruits) do
            local d = distanceTo(data.part)
            local text = data.highlight.Adornee and data.part.Parent and data.part.Parent.Name or "Fruit"
            if d < math.huge then text ..= string.format("\n%d m", math.floor(d)) end
            data.label.Text = text
        end

        local obj, dist = nearestFruit()
        goButton.Visible = obj ~= nil
        if obj then
            local distText = dist < math.huge and string.format(" (%d)", math.floor(dist)) or ""
            goButton.Text = flying and "✖ หยุดบิน" or ("✈ ไปเอาผล" .. distText)
            local data = fruits[obj]
            if data.live then
                timeButton.Text = "🍎 ผลอยู่! หายใน " .. format(CONFIG.DespawnSeconds - (os.clock() - data.seenAt))
            else
                timeButton.Text = "🍎 มีผลอยู่ในแมพ!"
            end
        else
            timeButton.Text = timeText()
        end
        task.wait(0.2)
    end
end)

-- ป้าย "รันติดแล้ว" เลื่อนลงกลางจอ แล้วจางหายเอง
local TweenService = game:GetService("TweenService")

local toast = Instance.new("TextLabel")
toast.AnchorPoint = Vector2.new(0.5, 0.5)
toast.Position = UDim2.fromScale(0.5, 0.3)
toast.Size = UDim2.fromOffset(280, 64)
toast.BackgroundColor3 = Color3.fromRGB(25, 25, 35)
toast.TextColor3 = Color3.new(1, 1, 1)
toast.Font = Enum.Font.GothamBold
toast.TextSize = 16
toast.Text = "✅ รันติดแล้ว!\nFruit Finder กำลังหาผล"
toast.Parent = gui
Instance.new("UICorner", toast).CornerRadius = UDim.new(0, 14)

local stroke = Instance.new("UIStroke", toast)
stroke.Color = Color3.fromRGB(255, 200, 0)
stroke.Thickness = 2
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

TweenService:Create(toast, TweenInfo.new(0.4, Enum.EasingStyle.Back),
    { Position = UDim2.fromScale(0.5, 0.4) }):Play()

task.delay(3, function()
    if not toast.Parent then return end
    local fade = TweenInfo.new(0.5)
    TweenService:Create(stroke, fade, { Transparency = 1 }):Play()
    local tween = TweenService:Create(toast, fade, { BackgroundTransparency = 1, TextTransparency = 1 })
    tween.Completed:Connect(function() toast:Destroy() end)
    tween:Play()
end)
