local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PhysicsService = game:GetService("PhysicsService")

local Player = Players.LocalPlayer

local IsTracking = false
local SelectedTarget = nil
local IsMinimized = false
local AutoBuyPan = true
local AutoStomp = true
local PanEnabled = true

-- HAND ATTACK
local HandAttackEnabled = false
local HandAttackDelay = 0.05
local LastHandAttack = 0
local PunchEvent = ReplicatedStorage:WaitForChild("PUNCHEVENT")

local HitboxSetting = {
    Size = 15,
    Alpha = 0.8,
    Color = Color3.fromRGB(255, 60, 60),
    Color2 = Color3.fromRGB(80, 200, 255),
    Rainbow = false,
    Gradient = false,
    Speed = 0.75,
    Body = false,
    Interval = 0.15,
}

local HitboxStore = {}
local HitboxClock = 0
local HitboxOn = false

local function HitboxListParts()
    if HitboxSetting.Body then
        return { "HumanoidRootPart", "UpperTorso", "LowerTorso", "Torso", "Head" }
    end
    return { "HumanoidRootPart" }
end

local function HitboxSizeVector()
    local N = math.clamp(HitboxSetting.Size, 1, 25)
    return Vector3.new(N, math.min(N, 15), math.min(N, 15))
end

local function HitboxColorNow()
    if HitboxSetting.Rainbow then
        return Color3.fromHSV((os.clock() * math.max(HitboxSetting.Speed, 0.05)) % 1, 1, 1)
    end
    if HitboxSetting.Gradient then
        local Phase = (os.clock() * math.max(HitboxSetting.Speed, 0.05)) % 1
        local Wave = 0.5 - 0.5 * math.cos(Phase * math.pi * 2)
        return HitboxSetting.Color:Lerp(HitboxSetting.Color2, Wave)
    end
    return HitboxSetting.Color
end

local function HitboxSavePart(Plr, Part)
    local Record = HitboxStore[Plr]
    if not Record then
        Record = {}
        HitboxStore[Plr] = Record
    end
    if Record[Part] == nil then
        Record[Part] = {
            Size = Part.Size,
            Color = Part.Color,
            Alpha = Part.Transparency,
            Collide = Part.CanCollide,
        }
    end
end

local function HitboxRestorePlayer(Plr)
    local Record = HitboxStore[Plr]
    if not Record then return end
    for Part, Data in pairs(Record) do
        if Part.Parent then
            pcall(function()
                Part.Size = Data.Size
                Part.Color = Data.Color
                Part.Transparency = Data.Alpha
                Part.CanCollide = Data.Collide
            end)
        end
    end
    HitboxStore[Plr] = nil
end

local function HitboxRestoreAll()
    for Plr in pairs(HitboxStore) do
        HitboxRestorePlayer(Plr)
    end
    HitboxStore = {}
end

local function HitboxApplyOne(Plr)
    local Char = Plr.Character
    if not Char then return end
    local Hum = Char:FindFirstChildOfClass("Humanoid")
    if not Hum or Hum.Health <= 0 then return end
    local Parts = HitboxListParts()
    local Size = HitboxSizeVector()
    local Color = HitboxColorNow()
    for Index = 1, #Parts do
        local Part = Char:FindFirstChild(Parts[Index])
        if Part and Part:IsA("BasePart") then
            HitboxSavePart(Plr, Part)
            if Part.Size ~= Size then
                pcall(function() Part.Size = Size end)
            end
            if Part.CanCollide then
                pcall(function() Part.CanCollide = false end)
            end
            if Part.Color ~= Color then
                pcall(function() Part.Color = Color end)
            end
            if Part.Transparency ~= HitboxSetting.Alpha then
                pcall(function() Part.Transparency = HitboxSetting.Alpha end)
            end
        end
    end
end

local function HitboxApplyTarget()
    if not HitboxOn then return end
    if SelectedTarget then
        HitboxApplyOne(SelectedTarget)
    end
end

local function HasPan()
    local char = Player.Character
    local backpack = Player:FindFirstChildOfClass("Backpack")
    local starterGear = Player:FindFirstChildOfClass("StarterGear")

    local function ContainsPan(Container)
        if not Container then return false end
        for _, Item in ipairs(Container:GetChildren()) do
            if Item:IsA("Tool") and string.find(string.lower(Item.Name), "pan", 1, true) then
                return true
            end
        end
        return false
    end
    return ContainsPan(backpack) or ContainsPan(char) or ContainsPan(starterGear)
end

local function buyPan()
    if HasPan() then return end
    local char = Player.Character or Player.CharacterAdded:Wait()
    local backpack = Player:WaitForChild("Backpack", 5)
    if not backpack then return end
    local button = workspace:FindFirstChild("Pan Buy button", true)
    if not button or not button:IsA("BasePart") then return end
    char:PivotTo(button.CFrame + Vector3.new(0, 2, 0))
    local prompt = button:FindFirstChildWhichIsA("ProximityPrompt", true)
    if not prompt then return end
    local tries = 0
    while not HasPan() and tries < 100 do
        if fireproximityprompt then
            pcall(fireproximityprompt, prompt)
        else
            pcall(function()
                prompt:InputHoldBegin()
                task.wait(0.02)
                prompt:InputHoldEnd()
            end)
        end
        task.wait(0.1)
        tries = tries + 1
    end
end

local DistancePad = 2
local ManualDistance = nil
local MoveSpeed = 70
local ClampFloor = true

local AttackDelay = 0.05
local EquipInterval = 0.2
local FirePanRemote = true

local PriorityKeywords = { "pan" }
local PunchTool = nil
local LastEquip = 0
local PunchCount = 0

local NoclipGroupName = "NoclipGroup"
local NoclipConn = nil
local NoclipOn = false
local OrgWalkSpeed = nil
local NoclipParts = {}
local NoclipSaved = {}
local NoclipChildConns = {}

pcall(function()
    PhysicsService:CreateCollisionGroup(NoclipGroupName)
    PhysicsService:SetCollisionGroupEnabled(NoclipGroupName, true)
end)
pcall(function()
    PhysicsService:CollisionGroupSetCollidable(NoclipGroupName, NoclipGroupName, false)
end)
pcall(function()
    PhysicsService:CollisionGroupSetCollidable(NoclipGroupName, "Default", false)
end)

local function ApplyNoclipToPart(Part)
    if not Part or not Part:IsA("BasePart") then return end
    if NoclipSaved[Part] == nil then
        NoclipSaved[Part] = {
            Collide = Part.CanCollide,
            Query = Part.CanQuery,
            Touch = Part.CanTouch,
            Group = Part.CollisionGroup,
        }
        table.insert(NoclipParts, Part)
    end
    pcall(function()
        Part.CanCollide = false
        Part.CanQuery = false
        Part.CanTouch = false
        Part.CollisionGroup = NoclipGroupName
    end)
end

local function RebuildNoclipParts(Char)
    for _, Conn in ipairs(NoclipChildConns) do
        pcall(function() Conn:Disconnect() end)
    end
    NoclipChildConns = {}
    NoclipParts = {}
    NoclipSaved = {}
    if not Char then return end
    for _, Part in ipairs(Char:GetDescendants()) do
        if Part:IsA("BasePart") then
            ApplyNoclipToPart(Part)
        end
    end
    local DescConn = Char.DescendantAdded:Connect(function(Desc)
        if Desc:IsA("BasePart") then
            ApplyNoclipToPart(Desc)
        end
    end)
    table.insert(NoclipChildConns, DescConn)
end

local function StartNoclip()
    if NoclipOn then return end
    NoclipOn = true
    RebuildNoclipParts(Player.Character)
    NoclipConn = RunService.Heartbeat:Connect(function()
        for Index = 1, #NoclipParts do
            local Part = NoclipParts[Index]
            if Part and Part.Parent then
                if Part.CanCollide then Part.CanCollide = false end
                if Part.CanQuery then Part.CanQuery = false end
                if Part.CanTouch then Part.CanTouch = false end
                if Part.CollisionGroup ~= NoclipGroupName then
                    pcall(function() Part.CollisionGroup = NoclipGroupName end)
                end
            end
        end
    end)
end

local function StopNoclip()
    if NoclipConn then
        NoclipConn:Disconnect()
        NoclipConn = nil
    end
    for _, Conn in ipairs(NoclipChildConns) do
        pcall(function() Conn:Disconnect() end)
    end
    NoclipChildConns = {}
    NoclipOn = false
    for Part, Data in pairs(NoclipSaved) do
        if Part and Part.Parent then
            pcall(function()
                Part.CanCollide = Data.Collide
                Part.CanQuery = Data.Query
                Part.CanTouch = Data.Touch
                Part.CollisionGroup = Data.Group
            end)
        end
    end
    NoclipParts = {}
    NoclipSaved = {}
end

local SmoothVel = Vector3.new(0, 0, 0)
local SmoothLook = Vector3.new(0, 0, -1)
local RetargetAcc = 0

local FloorParams = RaycastParams.new()
local FilterSet = pcall(function()
    FloorParams.FilterType = Enum.RaycastFilterType.Exclude
end)
if not FilterSet then
    pcall(function()
        FloorParams.FilterType = Enum.RaycastFilterType.Blacklist
    end)
end
FloorParams.IgnoreWater = true
pcall(function()
    FloorParams.RespectCanCollide = true
end)

local function NowTime() return os.clock() end

local function GetRoot(Char)
    if Char then return Char:FindFirstChild("HumanoidRootPart") end
    return nil
end

local function GetHumanoid(Char)
    if Char then return Char:FindFirstChildOfClass("Humanoid") end
    return nil
end

local function FlatDirection(V)
    local Flat = Vector3.new(V.X, 0, V.Z)
    if Flat.Magnitude < 0.001 then return Vector3.new(0, 0, -1) end
    return Flat.Unit
end

local function DisplayNameOf(Plr)
    if not Plr then return "khong" end
    if Plr.DisplayName ~= "" then return Plr.DisplayName end
    return Plr.Name
end

local function EffectiveDistance()
    if ManualDistance then return math.max(3, ManualDistance) end
    return math.max(4, HitboxSetting.Size * 0.5 + DistancePad)
end

local function FloorYAt(Position)
    local Filter = {}
    for _, Other in ipairs(Players:GetPlayers()) do
        if Other.Character then table.insert(Filter, Other.Character) end
    end
    if Player.Character then table.insert(Filter, Player.Character) end
    FloorParams.FilterDescendantsInstances = Filter
    local Origin = Position + Vector3.new(0, 20, 0)
    local Result = workspace:Raycast(Origin, Vector3.new(0, -200, 0), FloorParams)
    if Result then return Result.Position.Y end
    return nil
end

local function IsPriorityName(Name)
    local Lower = string.lower(Name)
    for _, Keyword in ipairs(PriorityKeywords) do
        if string.find(Lower, Keyword, 1, true) then return true end
    end
    return false
end

local function FindPriorityIn(Container)
    if not Container then return nil end
    for _, Item in ipairs(Container:GetChildren()) do
        if Item:IsA("Tool") and IsPriorityName(Item.Name) then return Item end
    end
    return nil
end

local function EnsureAnyTool(Char, Hum)
    if not PanEnabled then
        PunchTool = nil
        return nil
    end

    if PunchTool and PunchTool.Parent and PunchTool:IsDescendantOf(Char) and IsPriorityName(PunchTool.Name) then
        return PunchTool
    end
    local EquippedPrio = FindPriorityIn(Char)
    if EquippedPrio then
        PunchTool = EquippedPrio
        return PunchTool
    end
    local Backpack = Player:FindFirstChildOfClass("Backpack")
    local BagPrio = FindPriorityIn(Backpack)
    if BagPrio then
        local Now = NowTime()
        if Now - LastEquip >= EquipInterval then
            LastEquip = Now
            pcall(function() Hum:EquipTool(BagPrio) end)
        end
        return nil
    end
    return nil
end

-- THÁO CHẢO KHI TẮT
local function UnequipPan()
    local Char = Player.Character
    local Hum = GetHumanoid(Char)

    if not Char or not Hum then return end

    local Tool = Char:FindFirstChildOfClass("Tool")

    if Tool and IsPriorityName(Tool.Name) then
        pcall(function()
            Hum:UnequipTools()
        end)
    end

    PunchTool = nil
end

local function TargetAlive()
    local Target = SelectedTarget
    if not Target or not Target.Parent then return false end
    local Char = Target.Character
    local Root = GetRoot(Char)
    local Hum = GetHumanoid(Char)
    if not Root or not Hum or Hum.Health <= 0 then return false end
    return true
end

local function TargetExists()
    local Target = SelectedTarget
    if not Target or not Target.Parent then return false end
    local Char = Target.Character
    local Root = GetRoot(Char)
    local Hum = GetHumanoid(Char)
    if not Root or not Hum then return false end
    return true
end

local function PickNearestTarget()
    local MyRoot = GetRoot(Player.Character)
    local Best = nil
    local BestDist = math.huge
    for _, Other in ipairs(Players:GetPlayers()) do
        if Other ~= Player and Other.Character then
            local Root = GetRoot(Other.Character)
            local Hum = GetHumanoid(Other.Character)
            if Root and Hum and Hum.Health > 0 then
                local Dist = 0
                if MyRoot then
                    Dist = (Root.Position - MyRoot.Position).Magnitude
                end
                if Dist < BestDist then
                    BestDist = Dist
                    Best = Other
                end
            end
        end
    end
    return Best
end

local RagCache = {
    Target = nil,
    Time = 0,
    Value = false,
}
local RagCacheInterval = 0.25

local function ComputeIsRagdolled(Char)
    local Hum = GetHumanoid(Char)
    if not Hum then return false end
    if Hum.Health <= 0 then return true end
    if Hum.PlatformStand then return true end
    local State = Hum:GetState()
    if State == Enum.HumanoidStateType.Physics then return true end
    if State == Enum.HumanoidStateType.Ragdoll then return true end
    local MotorCount, MotorDisabled = 0, 0
    local HasConstraint = false
    for _, Desc in ipairs(Char:GetDescendants()) do
        if Desc:IsA("Motor6D") then
            MotorCount = MotorCount + 1
            if not Desc.Enabled then MotorDisabled = MotorDisabled + 1 end
        elseif Desc:IsA("BallSocketConstraint") or Desc:IsA("AlignPosition") then
            HasConstraint = true
        end
    end
    if MotorCount > 0 and MotorDisabled >= MotorCount * 0.5 then return true end
    if HasConstraint then return true end
    local Root = GetRoot(Char)
    local Head = Char:FindFirstChild("Head")
    if Root and Head and Head:IsA("BasePart") then
        if (Head.Position - Root.Position).Magnitude > 4 then return true end
    end
    return false
end

local function IsRagdolled(Char)
    local Now = os.clock()
    if RagCache.Target == Char and (Now - RagCache.Time) < RagCacheInterval then
        return RagCache.Value
    end
    local IsRag = ComputeIsRagdolled(Char)
    RagCache.Target = Char
    RagCache.Time = Now
    RagCache.Value = IsRag
    return IsRag
end

local BodyPosCache = {
    Target = nil,
    Time = 0,
    Pos = nil,
}
local BodyPosInterval = 0.15

local function GetTargetBodyPos(TChar)
    if not TChar then return nil end
    local Now = os.clock()
    if BodyPosCache.Target == TChar and (Now - BodyPosCache.Time) < BodyPosInterval then
        return BodyPosCache.Pos
    end
    local best, bestY = nil, -math.huge
    for _, Part in ipairs(TChar:GetDescendants()) do
        if Part:IsA("BasePart") then
            local n = Part.Name
            if n == "Head" or n == "UpperTorso" or n == "Torso" or n == "HumanoidRootPart" then
                if Part.Position.Y > bestY then
                    bestY = Part.Position.Y
                    best = Part
                end
            end
        end
    end
    local Pos = best and best.Position or nil
    BodyPosCache.Target = TChar
    BodyPosCache.Time = Now
    BodyPosCache.Pos = Pos
    return Pos
end

local StompHealthThreshold = 4.0
local StompHeight = 1.0
local StompReach = 3.0
local StompSnapDist = 8.0
local StompSpeed = 200
local StompFireCooldown = 0.15

local function MoveAboveTarget(Char, Target, Delta)
    local MyRoot = GetRoot(Char)
    local TChar = Target and Target.Character
    if not MyRoot or not TChar then return false end
    local BodyPos = GetTargetBodyPos(TChar)
    if not BodyPos then return false end

    local Desired = Vector3.new(BodyPos.X, BodyPos.Y + StompHeight, BodyPos.Z)
    local MyPos = MyRoot.Position
    local Diff = Desired - MyPos
    local Dist = Diff.Magnitude

    if Dist <= StompReach or Dist <= StompSnapDist then
        MyRoot.CFrame = CFrame.lookAt(Desired, Desired + Vector3.new(0, -1, 0) * 0.01 + Vector3.new(0, 0, 0.01))
        if MyRoot.AssemblyLinearVelocity.Magnitude > 0.01 then
            MyRoot.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
        end
        if MyRoot.AssemblyAngularVelocity.Magnitude > 0.01 then
            MyRoot.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
        end
        return true
    end

    local Dt = math.min(Delta or 0.02, 0.05)
    local Step = math.min(Dist, StompSpeed * Dt)
    local NewPos = MyPos + Diff.Unit * Step
    MyRoot.CFrame = CFrame.new(NewPos)
    if MyRoot.AssemblyLinearVelocity.Magnitude > 0.01 then
        MyRoot.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    end
    if MyRoot.AssemblyAngularVelocity.Magnitude > 0.01 then
        MyRoot.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
    end
    return false
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "FollowMenuV7"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.DisplayOrder = 999
ScreenGui.Parent = Player:WaitForChild("PlayerGui")

local MainFrame = Instance.new("Frame")
MainFrame.Size = UDim2.new(0, 230, 0, 292)
MainFrame.Position = UDim2.new(0, 40, 0, 130)
MainFrame.BackgroundColor3 = Color3.fromRGB(28, 28, 30)
MainFrame.BorderSizePixel = 0
MainFrame.Active = true
MainFrame.ZIndex = 10
MainFrame.Parent = ScreenGui

local MainCorner = Instance.new("UICorner")
MainCorner.CornerRadius = UDim.new(0, 8)
MainCorner.Parent = MainFrame

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Size = UDim2.new(1, -34, 0, 32)
TitleLabel.BackgroundColor3 = Color3.fromRGB(18, 18, 20)
TitleLabel.TextColor3 = Color3.fromRGB(235, 235, 235)
TitleLabel.TextSize = 12
TitleLabel.Font = Enum.Font.SourceSansBold
TitleLabel.Text = "Sora Đáng Yêu"
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Active = true
TitleLabel.ZIndex = 11
TitleLabel.Parent = MainFrame

local TitleCorner = Instance.new("UICorner")
TitleCorner.CornerRadius = UDim.new(0, 8)
TitleCorner.Parent = TitleLabel

local MinimizeBtn = Instance.new("TextButton")
MinimizeBtn.Size = UDim2.new(0, 28, 0, 26)
MinimizeBtn.Position = UDim2.new(1, -30, 0, 3)
MinimizeBtn.BackgroundColor3 = Color3.fromRGB(48, 48, 50)
MinimizeBtn.TextColor3 = Color3.fromRGB(240, 240, 240)
MinimizeBtn.TextSize = 13
MinimizeBtn.Font = Enum.Font.SourceSansBold
MinimizeBtn.Text = "-"
MinimizeBtn.ZIndex = 12
MinimizeBtn.Active = true
MinimizeBtn.AutoButtonColor = true
MinimizeBtn.Parent = MainFrame

local MinCorner = Instance.new("UICorner")
MinCorner.CornerRadius = UDim.new(0, 5)
MinCorner.Parent = MinimizeBtn

local Container = Instance.new("Frame")
Container.Size = UDim2.new(1, 0, 1, -32)
Container.Position = UDim2.new(0, 0, 0, 32)
Container.BackgroundTransparency = 1
Container.ZIndex = 11
Container.Parent = MainFrame

local ToggleBtn = Instance.new("TextButton")
ToggleBtn.Size = UDim2.new(1, -16, 0, 34)
ToggleBtn.Position = UDim2.new(0, 8, 0, 6)
ToggleBtn.BackgroundColor3 = Color3.fromRGB(58, 58, 60)
ToggleBtn.TextColor3 = Color3.fromRGB(245, 245, 245)
ToggleBtn.TextSize = 15
ToggleBtn.Font = Enum.Font.SourceSansBold
ToggleBtn.Text = "BẬT"
ToggleBtn.ZIndex = 12
ToggleBtn.Active = true
ToggleBtn.AutoButtonColor = true
ToggleBtn.Parent = Container

local ToggleCorner = Instance.new("UICorner")
ToggleCorner.CornerRadius = UDim.new(0, 6)
ToggleCorner.Parent = ToggleBtn

local SelectBtn = Instance.new("TextButton")
SelectBtn.Size = UDim2.new(1, -16, 0, 28)
SelectBtn.Position = UDim2.new(0, 8, 0, 44)
SelectBtn.BackgroundColor3 = Color3.fromRGB(70, 90, 140)
SelectBtn.TextColor3 = Color3.fromRGB(245, 245, 245)
SelectBtn.TextSize = 12
SelectBtn.Font = Enum.Font.SourceSansBold
SelectBtn.Text = "Chọn Target"
SelectBtn.ZIndex = 12
SelectBtn.Active = true
SelectBtn.AutoButtonColor = true
SelectBtn.Parent = Container

local SelectCorner = Instance.new("UICorner")
SelectCorner.CornerRadius = UDim.new(0, 6)
SelectCorner.Parent = SelectBtn

local BuyPanBtn = Instance.new("TextButton")
BuyPanBtn.Size = UDim2.new(1, -16, 0, 26)
BuyPanBtn.Position = UDim2.new(0, 8, 0, 76)
BuyPanBtn.BackgroundColor3 = Color3.fromRGB(0, 140, 70)
BuyPanBtn.TextColor3 = Color3.fromRGB(245, 245, 245)
BuyPanBtn.TextSize = 11
BuyPanBtn.Font = Enum.Font.SourceSansBold
BuyPanBtn.Text = "Mua chảo: BẬT"
BuyPanBtn.ZIndex = 12
BuyPanBtn.Active = true
BuyPanBtn.AutoButtonColor = true
BuyPanBtn.Parent = Container

local BuyPanCorner = Instance.new("UICorner")
BuyPanCorner.CornerRadius = UDim.new(0, 6)
BuyPanCorner.Parent = BuyPanBtn

local StompBtn = Instance.new("TextButton")
StompBtn.Size = UDim2.new(1, -16, 0, 26)
StompBtn.Position = UDim2.new(0, 8, 0, 106)
StompBtn.BackgroundColor3 = Color3.fromRGB(140, 70, 0)
StompBtn.TextColor3 = Color3.fromRGB(245, 245, 245)
StompBtn.TextSize = 11
StompBtn.Font = Enum.Font.SourceSansBold
StompBtn.Text = "Stomp: BẬT"
StompBtn.ZIndex = 12
StompBtn.Active = true
StompBtn.AutoButtonColor = true
StompBtn.Parent = Container

local StompCorner = Instance.new("UICorner")
StompCorner.CornerRadius = UDim.new(0, 6)
StompCorner.Parent = StompBtn

-- NÚT ĐÁNH TAY
local HandAttackBtn = Instance.new("TextButton")
HandAttackBtn.Size = UDim2.new(1, -16, 0, 26)
HandAttackBtn.Position = UDim2.new(0, 8, 0, 136)
HandAttackBtn.BackgroundColor3 = Color3.fromRGB(90, 90, 94)
HandAttackBtn.TextColor3 = Color3.fromRGB(245, 245, 245)
HandAttackBtn.TextSize = 11
HandAttackBtn.Font = Enum.Font.SourceSansBold
HandAttackBtn.Text = "Đánh tay: TẮT"
HandAttackBtn.ZIndex = 12
HandAttackBtn.Active = true
HandAttackBtn.AutoButtonColor = true
HandAttackBtn.Parent = Container

local HandAttackCorner = Instance.new("UICorner")
HandAttackCorner.CornerRadius = UDim.new(0, 6)
HandAttackCorner.Parent = HandAttackBtn

-- NÚT BẬT/TẮT CHẢO
local PanAttackBtn = Instance.new("TextButton")
PanAttackBtn.Size = UDim2.new(1, -16, 0, 26)
PanAttackBtn.Position = UDim2.new(0, 8, 0, 166)
PanAttackBtn.BackgroundColor3 = Color3.fromRGB(0, 140, 70)
PanAttackBtn.TextColor3 = Color3.fromRGB(245, 245, 245)
PanAttackBtn.TextSize = 11
PanAttackBtn.Font = Enum.Font.SourceSansBold
PanAttackBtn.Text = "Chảo: BẬT"
PanAttackBtn.ZIndex = 12
PanAttackBtn.Active = true
PanAttackBtn.AutoButtonColor = true
PanAttackBtn.Parent = Container

local PanAttackCorner = Instance.new("UICorner")
PanAttackCorner.CornerRadius = UDim.new(0, 6)
PanAttackCorner.Parent = PanAttackBtn

local InfoLabel = Instance.new("TextLabel")
InfoLabel.Size = UDim2.new(1, -16, 0, 50)
InfoLabel.Position = UDim2.new(0, 8, 0, 196)
InfoLabel.BackgroundTransparency = 1
InfoLabel.TextColor3 = Color3.fromRGB(160, 220, 160)
InfoLabel.TextSize = 10
InfoLabel.Font = Enum.Font.SourceSans
InfoLabel.TextWrapped = true
InfoLabel.TextXAlignment = Enum.TextXAlignment.Left
InfoLabel.Text = "Đích: chưa chọn"
InfoLabel.ZIndex = 12
InfoLabel.Parent = Container

local DebugFrame = Instance.new("Frame")
DebugFrame.Name = "DebugFrame"
DebugFrame.Size = UDim2.new(0, 270, 0, 170)
DebugFrame.Position = UDim2.new(0, 280, 0, 400)
DebugFrame.BackgroundColor3 = Color3.fromRGB(15, 15, 18)
DebugFrame.BorderSizePixel = 0
DebugFrame.ZIndex = 100
DebugFrame.Active = true
DebugFrame.Parent = ScreenGui

local DebugCorner = Instance.new("UICorner")
DebugCorner.CornerRadius = UDim.new(0, 6)
DebugCorner.Parent = DebugFrame

local DebugTitle = Instance.new("TextLabel")
DebugTitle.Size = UDim2.new(1, 0, 0, 22)
DebugTitle.BackgroundColor3 = Color3.fromRGB(30, 30, 34)
DebugTitle.TextColor3 = Color3.fromRGB(255, 220, 120)
DebugTitle.TextSize = 11
DebugTitle.Font = Enum.Font.SourceSansBold
DebugTitle.Text = " DEBUG STOMP (LOW TOP HP<4)"
DebugTitle.TextXAlignment = Enum.TextXAlignment.Left
DebugTitle.ZIndex = 101
DebugTitle.Parent = DebugFrame

local DebugLabel = Instance.new("TextLabel")
DebugLabel.Size = UDim2.new(1, -8, 1, -26)
DebugLabel.Position = UDim2.new(0, 4, 0, 24)
DebugLabel.BackgroundTransparency = 1
DebugLabel.TextColor3 = Color3.fromRGB(200, 255, 200)
DebugLabel.TextSize = 10
DebugLabel.Font = Enum.Font.Code
DebugLabel.TextWrapped = true
DebugLabel.TextXAlignment = Enum.TextXAlignment.Left
DebugLabel.TextYAlignment = Enum.TextYAlignment.Top
DebugLabel.Text = "..."
DebugLabel.ZIndex = 101
DebugLabel.Parent = DebugFrame

local PlayerListFrame = Instance.new("Frame")
PlayerListFrame.Name = "PlayerListFrame"
PlayerListFrame.Size = UDim2.new(0, 230, 0, 260)
PlayerListFrame.Position = UDim2.new(0, 280, 0, 130)
PlayerListFrame.BackgroundColor3 = Color3.fromRGB(24, 24, 26)
PlayerListFrame.BorderSizePixel = 0
PlayerListFrame.Visible = false
PlayerListFrame.ZIndex = 50
PlayerListFrame.Active = true
PlayerListFrame.Parent = ScreenGui

local PlayerListCorner = Instance.new("UICorner")
PlayerListCorner.CornerRadius = UDim.new(0, 8)
PlayerListCorner.Parent = PlayerListFrame

local PlayerListTitle = Instance.new("TextLabel")
PlayerListTitle.Size = UDim2.new(1, -32, 0, 30)
PlayerListTitle.Position = UDim2.new(0, 0, 0, 0)
PlayerListTitle.BackgroundColor3 = Color3.fromRGB(18, 18, 20)
PlayerListTitle.TextColor3 = Color3.fromRGB(235, 235, 235)
PlayerListTitle.TextSize = 12
PlayerListTitle.Font = Enum.Font.SourceSansBold
PlayerListTitle.Text = " Chọn người chơi"
PlayerListTitle.TextXAlignment = Enum.TextXAlignment.Left
PlayerListTitle.Active = true
PlayerListTitle.ZIndex = 51
PlayerListTitle.Parent = PlayerListFrame

local PlayerListTitleCorner = Instance.new("UICorner")
PlayerListTitleCorner.CornerRadius = UDim.new(0, 8)
PlayerListTitleCorner.Parent = PlayerListTitle

local CloseListBtn = Instance.new("TextButton")
CloseListBtn.Size = UDim2.new(0, 28, 0, 26)
CloseListBtn.Position = UDim2.new(1, -30, 0, 2)
CloseListBtn.BackgroundColor3 = Color3.fromRGB(140, 50, 50)
CloseListBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CloseListBtn.TextSize = 13
CloseListBtn.Font = Enum.Font.SourceSansBold
CloseListBtn.Text = "X"
CloseListBtn.ZIndex = 52
CloseListBtn.Active = true
CloseListBtn.AutoButtonColor = true
CloseListBtn.Parent = PlayerListFrame

local CloseListCorner = Instance.new("UICorner")
CloseListCorner.CornerRadius = UDim.new(0, 4)
CloseListCorner.Parent = CloseListBtn

CloseListBtn.MouseButton1Click:Connect(function()
    PlayerListFrame.Visible = false
end)

local PlayerListScroll = Instance.new("ScrollingFrame")
PlayerListScroll.Name = "PlayerListScroll"
PlayerListScroll.Size = UDim2.new(1, -8, 1, -36)
PlayerListScroll.Position = UDim2.new(0, 4, 0, 34)
PlayerListScroll.BackgroundTransparency = 1
PlayerListScroll.BorderSizePixel = 0
PlayerListScroll.ScrollBarThickness = 6
PlayerListScroll.ScrollBarImageColor3 = Color3.fromRGB(120, 120, 140)
PlayerListScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
PlayerListScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
PlayerListScroll.ScrollingDirection = Enum.ScrollingDirection.Y
PlayerListScroll.ElasticBehavior = Enum.ElasticBehavior.Never
PlayerListScroll.ZIndex = 51
PlayerListScroll.Active = true
PlayerListScroll.Parent = PlayerListFrame

local PlayerListLayout = Instance.new("UIListLayout")
PlayerListLayout.Padding = UDim.new(0, 4)
PlayerListLayout.SortOrder = Enum.SortOrder.LayoutOrder
PlayerListLayout.Parent = PlayerListScroll

local PlayerButtons = {}
local SelectDebounce = 0

local function RefreshInfo()
    if IsTracking then
        InfoLabel.TextColor3 = Color3.fromRGB(150, 240, 150)
        InfoLabel.Text = "Đích: " .. DisplayNameOf(SelectedTarget) .. "\nHB: " .. tostring(HitboxSetting.Size) .. " | KC: " .. string.format("%.1f", EffectiveDistance()) .. " | cú: " .. tostring(PunchCount)
    else
        InfoLabel.TextColor3 = Color3.fromRGB(170, 170, 170)
        InfoLabel.Text = "Đích: " .. DisplayNameOf(SelectedTarget) .. "\nHB: " .. tostring(HitboxSetting.Size) .. " | KC: " .. string.format("%.1f", EffectiveDistance())
    end
end

local function ClearTargetState()
    RagCache.Target = nil
    RagCache.Time = 0
    RagCache.Value = false
    BodyPosCache.Target = nil
    BodyPosCache.Time = 0
    BodyPosCache.Pos = nil
    IsStomping = false
    StompFiring = false
    IsOnTarget = false
    LastStompFire = 0
    PunchTool = nil
end

local function OnSelectPlayer(Other)
    if Other == SelectedTarget then
        PlayerListFrame.Visible = false
        return
    end
    local OldTarget = SelectedTarget
    if OldTarget then
        HitboxRestorePlayer(OldTarget)
    end
    ClearTargetState()
    SelectedTarget = Other
    RefreshInfo()
    PlayerListFrame.Visible = false
    SelectBtn.Text = "Đã chọn: " .. DisplayNameOf(Other)
    SelectBtn.BackgroundColor3 = Color3.fromRGB(40, 120, 70)
    if IsTracking and Other then
        HitboxOn = true
        HitboxApplyOne(Other)
    end
end

local function RefreshPlayerList()
    for _, Btn in pairs(PlayerButtons) do
        if Btn and Btn.Parent then Btn:Destroy() end
    end
    PlayerButtons = {}

    local Index = 0
    for _, Other in ipairs(Players:GetPlayers()) do
        if Other ~= Player then
            local Btn = Instance.new("TextButton")
            Btn.Size = UDim2.new(1, -4, 0, 28)
            Btn.LayoutOrder = Index
            Btn.BackgroundColor3 = Color3.fromRGB(50, 50, 54)
            Btn.TextColor3 = Color3.fromRGB(240, 240, 240)
            Btn.TextSize = 12
            Btn.Font = Enum.Font.SourceSans
            Btn.Text = DisplayNameOf(Other) .. " (@" .. Other.Name .. ")"
            Btn.ZIndex = 52
            Btn.Active = true
            Btn.AutoButtonColor = true
            Btn.Parent = PlayerListScroll

            local BtnCorner = Instance.new("UICorner")
            BtnCorner.CornerRadius = UDim.new(0, 4)
            BtnCorner.Parent = Btn

            if Other == SelectedTarget then
                Btn.BackgroundColor3 = Color3.fromRGB(40, 120, 70)
            end

            Btn.MouseButton1Click:Connect(function()
                local Now = os.clock()
                if Now - SelectDebounce < 0.15 then return end
                SelectDebounce = Now
                OnSelectPlayer(Other)
            end)

            PlayerButtons[Other] = Btn
            Index = Index + 1
        end
    end
end

SelectBtn.MouseButton1Click:Connect(function()
    PlayerListFrame.Visible = not PlayerListFrame.Visible
    if PlayerListFrame.Visible then
        RefreshPlayerList()
    end
end)

Players.PlayerAdded:Connect(function()
    if PlayerListFrame.Visible then RefreshPlayerList() end
end)

Players.PlayerRemoving:Connect(function(Other)
    if HitboxStore[Other] then HitboxRestorePlayer(Other) end
    if SelectedTarget == Other then
        SelectedTarget = nil
        ClearTargetState()
        SelectBtn.Text = "Chọn Target"
        SelectBtn.BackgroundColor3 = Color3.fromRGB(70, 90, 140)
        if IsTracking then
            HitboxRestoreAll()
            StopNoclip()
            IsTracking = false
            HitboxOn = false
            local Hum = GetHumanoid(Player.Character)
            if Hum then
                Hum.AutoRotate = true
                if OrgWalkSpeed ~= nil then
                    Hum.WalkSpeed = OrgWalkSpeed
                    OrgWalkSpeed = nil
                end
            end
            UpdateToggleVisual()
        end
        RefreshInfo()
    end
    if PlayerListFrame.Visible then RefreshPlayerList() end
end)

local function UpdateToggleVisual()
    if IsTracking then
        ToggleBtn.Text = "ĐANG BẬT"
        ToggleBtn.BackgroundColor3 = Color3.fromRGB(0, 165, 80)
    else
        ToggleBtn.Text = "BẬT"
        ToggleBtn.BackgroundColor3 = Color3.fromRGB(58, 58, 60)
    end
    RefreshInfo()
end

local function UpdateBuyPanVisual()
    if AutoBuyPan then
        BuyPanBtn.Text = "Mua chảo: BẬT"
        BuyPanBtn.BackgroundColor3 = Color3.fromRGB(0, 140, 70)
    else
        BuyPanBtn.Text = "Mua chảo: TẮT"
        BuyPanBtn.BackgroundColor3 = Color3.fromRGB(90, 90, 94)
    end
end

local function UpdateStompVisual()
    if AutoStomp then
        StompBtn.Text = "Stomp: BẬT"
        StompBtn.BackgroundColor3 = Color3.fromRGB(140, 70, 0)
    else
        StompBtn.Text = "Stomp: TẮT"
        StompBtn.BackgroundColor3 = Color3.fromRGB(90, 90, 94)
    end
end

local function UpdateHandAttackVisual()
    if HandAttackEnabled then
        HandAttackBtn.Text = "Đánh tay: BẬT"
        HandAttackBtn.BackgroundColor3 = Color3.fromRGB(0, 165, 80)
    else
        HandAttackBtn.Text = "Đánh tay: TẮT"
        HandAttackBtn.BackgroundColor3 = Color3.fromRGB(90, 90, 94)
    end
end

-- CẬP NHẬT GIAO DIỆN CHẢO
local function UpdatePanAttackVisual()
    if PanEnabled then
        PanAttackBtn.Text = "Chảo: BẬT"
        PanAttackBtn.BackgroundColor3 = Color3.fromRGB(0, 140, 70)
    else
        PanAttackBtn.Text = "Chảo: TẮT"
        PanAttackBtn.BackgroundColor3 = Color3.fromRGB(90, 90, 94)
    end
end

HandAttackBtn.MouseButton1Click:Connect(function()
    HandAttackEnabled = not HandAttackEnabled
    UpdateHandAttackVisual()
end)

PanAttackBtn.MouseButton1Click:Connect(function()
    PanEnabled = not PanEnabled

    if not PanEnabled then
        UnequipPan()
    end

    UpdatePanAttackVisual()
end)

BuyPanBtn.MouseButton1Click:Connect(function()
    AutoBuyPan = not AutoBuyPan
    UpdateBuyPanVisual()
end)

StompBtn.MouseButton1Click:Connect(function()
    AutoStomp = not AutoStomp
    if not AutoStomp then
        IsStomping = false
        StompFiring = false
        IsOnTarget = false
    end
    UpdateStompVisual()
end)

MinimizeBtn.MouseButton1Click:Connect(function()
    IsMinimized = not IsMinimized
    if IsMinimized then
        Container.Visible = false
        MainFrame.Size = UDim2.new(0, 230, 0, 32)
        MinimizeBtn.Text = "+"
    else
        Container.Visible = true
        MainFrame.Size = UDim2.new(0, 230, 0, 292)
        MinimizeBtn.Text = "-"
    end
end)

local Dragging = false
local DragStart = nil
local DragOrigin = nil
local DragOffsetList = nil

local function IsDragInput(Input)
    return Input.UserInputType == Enum.UserInputType.Touch or Input.UserInputType == Enum.UserInputType.MouseButton1 or Input.UserInputType == Enum.UserInputType.MouseMovement
end

local function SyncListToMain()
    if not PlayerListFrame then return end
    if DragOffsetList then
        PlayerListFrame.Position = UDim2.new(
            MainFrame.Position.X.Scale,
            MainFrame.Position.X.Offset + DragOffsetList.X,
            MainFrame.Position.Y.Scale,
            MainFrame.Position.Y.Offset + DragOffsetList.Y
        )
    end
end

TitleLabel.InputBegan:Connect(function(Input)
    if IsDragInput(Input) then
        Dragging = true
        DragStart = Vector2.new(Input.Position.X, Input.Position.Y)
        DragOrigin = MainFrame.Position
        DragOffsetList = Vector2.new(
            PlayerListFrame.Position.X.Offset - MainFrame.Position.X.Offset,
            PlayerListFrame.Position.Y.Offset - MainFrame.Position.Y.Offset
        )
    end
end)

PlayerListTitle.InputBegan:Connect(function(Input)
    if IsDragInput(Input) then
        Dragging = true
        DragStart = Vector2.new(Input.Position.X, Input.Position.Y)
        DragOrigin = MainFrame.Position
        DragOffsetList = Vector2.new(
            PlayerListFrame.Position.X.Offset - MainFrame.Position.X.Offset,
            PlayerListFrame.Position.Y.Offset - MainFrame.Position.Y.Offset
        )
    end
end)

UserInputService.InputChanged:Connect(function(Input)
    if not Dragging then return end
    if Input.UserInputType ~= Enum.UserInputType.Touch and Input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
    local Delta = Vector2.new(Input.Position.X, Input.Position.Y) - DragStart
    MainFrame.Position = UDim2.new(DragOrigin.X.Scale, DragOrigin.X.Offset + Delta.X, DragOrigin.Y.Scale, DragOrigin.Y.Offset + Delta.Y)
    SyncListToMain()
end)

UserInputService.InputEnded:Connect(function(Input)
    if Input.UserInputType == Enum.UserInputType.Touch or Input.UserInputType == Enum.UserInputType.MouseButton1 then
        Dragging = false
    end
end)

local function ApplyTrackingState(State)
    if State and not SelectedTarget then
        InfoLabel.TextColor3 = Color3.fromRGB(255, 120, 120)
        InfoLabel.Text = "Chưa chọn target!\nHãy bấm 'Chọn Target' trước."
        return
    end

    IsTracking = State and true or false
    ClearTargetState()
    if IsTracking then
        StartNoclip()
        local Hum = GetHumanoid(Player.Character)
        if Hum then
            Hum.AutoRotate = false
            if OrgWalkSpeed == nil then OrgWalkSpeed = Hum.WalkSpeed end
            Hum.WalkSpeed = 0
        end
        local Root = GetRoot(Player.Character)
        if Root then SmoothLook = FlatDirection(Root.CFrame.LookVector) end
        HitboxOn = true
        HitboxApplyTarget()
        if AutoBuyPan and not HasPan() then
            task.spawn(function()
                pcall(buyPan)
            end)
        end
    else
        HitboxOn = false
        HitboxRestoreAll()
        StopNoclip()
        local Hum = GetHumanoid(Player.Character)
        if Hum then
            Hum.AutoRotate = true
            if OrgWalkSpeed ~= nil then
                Hum.WalkSpeed = OrgWalkSpeed
                OrgWalkSpeed = nil
            end
        end
    end
    UpdateToggleVisual()
end

ToggleBtn.MouseButton1Click:Connect(function()
    ApplyTrackingState(not IsTracking)
end)

Player.CharacterAdded:Connect(function(Char)
    HitboxRestoreAll()
    ClearTargetState()
    task.wait(0.3)
    if IsTracking then
        if NoclipOn then
            RebuildNoclipParts(Char)
        else
            StartNoclip()
        end
        for _, Part in ipairs(Char:GetDescendants()) do
            if Part:IsA("BasePart") then
                pcall(function()
                    Part.CanCollide = false
                    Part.CanQuery = false
                    Part.CanTouch = false
                    Part.CollisionGroup = NoclipGroupName
                end)
            end
        end
        local Hum = GetHumanoid(Char)
        if Hum then
            OrgWalkSpeed = Hum.WalkSpeed
            Hum.WalkSpeed = 0
            Hum.AutoRotate = false
        end
        HitboxOn = true
        HitboxApplyTarget()
        if AutoBuyPan and not HasPan() then
            task.spawn(function()
                pcall(buyPan)
            end)
        end
        UpdateToggleVisual()
    end
end)

local NetFolder = nil
pcall(function()
    local Modules = ReplicatedStorage:FindFirstChild("Modules")
    if Modules then
        NetFolder = Modules:FindFirstChild("Net")
    end
end)

local panHitRemote = nil
pcall(function()
    if NetFolder then
        panHitRemote = NetFolder:FindFirstChild("RE/panHit")
    end
end)

local StompEvent = nil
pcall(function()
    StompEvent = ReplicatedStorage:FindFirstChild("STOMPEVENT")
end)

local IsStomping = false
local StompFiring = false
local IsOnTarget = false
local LastStompFire = 0

task.spawn(function()
    local LastEquipCheck = 0
    while true do
        task.wait(AttackDelay)
        if IsTracking then
            local Char = Player.Character
            local Hum = GetHumanoid(Char)
            if Char and Hum and Hum.Health > 0 then
                local Target = SelectedTarget
                local TargetDead = false
                local CanStomp = false

                if Target and Target.Character then
                    local TChar = Target.Character
                    local THum = GetHumanoid(TChar)
                    if THum then
                        if THum.Health <= 0 then
                            TargetDead = true
                        elseif AutoStomp and THum.Health < StompHealthThreshold and IsRagdolled(TChar) then
                            CanStomp = true
                        end
                    end
                end

                if CanStomp and not TargetDead then
                    IsStomping = true
                    if IsOnTarget then
                        local NowStomp = os.clock()
                        if NowStomp - LastStompFire >= StompFireCooldown then
                            LastStompFire = NowStomp
                            StompFiring = true
                            local StompOK = false
                            if StompEvent and StompEvent:IsA("RemoteEvent") then
                                StompOK = pcall(function()
                                    StompEvent:FireServer()
                                end)
                                if not StompOK then
                                    StompOK = pcall(function()
                                        StompEvent:FireServer(Target.Character)
                                    end)
                                end
                            end
                            if StompOK then
                                PunchCount = PunchCount + 1
                            end
                        end
                    end
                else
                    IsStomping = false
                    StompFiring = false
                    IsOnTarget = false

                    -- CHỈ ĐÁNH BẰNG CHẢO KHI PanEnabled = true
                    if not TargetDead and PanEnabled then
                        local Tool = Char:FindFirstChildOfClass("Tool")
                        local Now = os.clock()

                        if not Tool and (Now - LastEquipCheck >= EquipInterval) then
                            LastEquipCheck = Now
                            EnsureAnyTool(Char, Hum)
                            Tool = Char:FindFirstChildOfClass("Tool")

                        elseif Tool and not IsPriorityName(Tool.Name) then
                            if Now - LastEquipCheck >= EquipInterval then
                                LastEquipCheck = Now
                                local Backpack = Player:FindFirstChildOfClass("Backpack")
                                local BagPrio = FindPriorityIn(Backpack)
                                if BagPrio then
                                    pcall(function()
                                        Hum:EquipTool(BagPrio)
                                    end)
                                end
                            end
                        end

                        if FirePanRemote then
                            if not panHitRemote or not panHitRemote.Parent then
                                pcall(function()
                                    local Modules = ReplicatedStorage:FindFirstChild("Modules")
                                    local Net = Modules and Modules:FindFirstChild("Net")
                                    panHitRemote = Net and Net:FindFirstChild("RE/panHit")
                                end)
                            end

                            if panHitRemote and panHitRemote:IsA("RemoteEvent") then
                                pcall(function()
                                    panHitRemote:FireServer(1)
                                end)
                                PunchCount = PunchCount + 1
                            end
                        end

                        if Tool and Tool.Parent == Char and IsPriorityName(Tool.Name) then
                            pcall(function()
                                Tool.Enabled = true
                            end)
                            pcall(function()
                                Tool:Activate()
                            end)
                        end
                    end
                end
            end
        end
    end
end)

local FootOffset = 0.35
local UnderFootHeight = -10.8
local GroundSink = 3

local function UpdateFollow(Delta)
    if not IsTracking then return end
    if not TargetExists() then return end
    local Target = SelectedTarget
    local MyChar = Player.Character
    local MyRoot = GetRoot(MyChar)
    local TargetRoot = GetRoot(Target.Character)
    if not MyRoot or not TargetRoot then return end

    if not NoclipOn then
        StartNoclip()
    end
    if #NoclipParts == 0 and MyChar then
        RebuildNoclipParts(MyChar)
    end

    if IsStomping then
        local TChar = Target.Character
        local THum = GetHumanoid(TChar)
        if AutoStomp and THum and THum.Health > 0 and THum.Health < StompHealthThreshold and IsRagdolled(TChar) then
            IsOnTarget = MoveAboveTarget(MyChar, Target, Delta)
            return
        end
        IsStomping = false
        StompFiring = false
        IsOnTarget = false
    end

    local Dt = math.min(Delta, 0.05)
    local TargetVel = TargetRoot.AssemblyLinearVelocity
    local VelAlpha = 1 - math.exp(-16 * Dt)
    SmoothVel = SmoothVel:Lerp(Vector3.new(TargetVel.X, 0, TargetVel.Z), VelAlpha)

    local MyPos = MyRoot.Position
    local ToMe = FlatDirection(MyPos - TargetRoot.Position)
    if ToMe.Magnitude < 0.001 then
        ToMe = Vector3.new(0, 0, 1)
    end

    local Desired = TargetRoot.Position + ToMe * FootOffset
    Desired = Vector3.new(Desired.X, TargetRoot.Position.Y + UnderFootHeight, Desired.Z)

    if ClampFloor then
        local Ground = FloorYAt(Desired)
        if Ground then
            local MinY = Ground - GroundSink
            if Desired.Y < MinY then
                Desired = Vector3.new(Desired.X, MinY, Desired.Z)
            end
        end
    end

    local Diff = Desired - MyPos
    local DiffLength = Diff.Magnitude

    local LookTarget = TargetRoot.Position + Vector3.new(0, 8, 0)
    local LookDir = (LookTarget - MyPos)
    if LookDir.Magnitude < 0.001 then
        LookDir = Vector3.new(0, 1, 0)
    else
        LookDir = LookDir.Unit
    end

    if DiffLength > 0.08 then
        local Step = math.min(DiffLength, MoveSpeed * Dt)
        local NewPos = MyPos + Diff.Unit * Step
        MyRoot.CFrame = CFrame.lookAt(NewPos, NewPos + LookDir)
    else
        local HoldPos = MyPos
        MyRoot.CFrame = CFrame.lookAt(HoldPos, HoldPos + LookDir)
    end

    if MyRoot.AssemblyLinearVelocity.Magnitude > 0.01 then
        MyRoot.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    end
    if MyRoot.AssemblyAngularVelocity.Magnitude > 0.01 then
        MyRoot.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
    end
end

RunService.RenderStepped:Connect(UpdateFollow)

RunService.Heartbeat:Connect(function(Delta)
    if not HitboxOn then return end
    HitboxClock = HitboxClock + Delta
    if HitboxClock >= HitboxSetting.Interval then
        HitboxClock = 0
        pcall(HitboxApplyTarget)
    end
end)

-- VÒNG LẶP ĐÁNH TAY RIÊNG
RunService.Heartbeat:Connect(function()
    if not HandAttackEnabled then return end

    local Now = os.clock()
    if Now - LastHandAttack < HandAttackDelay then return end
    LastHandAttack = Now

    if PunchEvent and PunchEvent.Parent then
        pcall(function()
            PunchEvent:FireServer(1)
        end)
    end
end)

task.spawn(function()
    while true do
        task.wait(1.0)
        if IsTracking then RefreshInfo() end
    end
end)

local function UpdateDebugLabel()
    local Target = SelectedTarget
    if not Target or not Target.Character then
        DebugLabel.Text = "Target: nil"
        return
    end
    local TChar = Target.Character
    local THum = GetHumanoid(TChar)
    if not THum then
        DebugLabel.Text = "Target: no humanoid"
        return
    end
    local Rag = IsRagdolled(TChar)
    local Health = THum.Health
    local MyRoot = GetRoot(Player.Character)
    local TRoot = GetRoot(TChar)
    local Dist = "?"
    local AboveDist = "?"
    if MyRoot and TRoot then
        Dist = string.format("%.1f", (MyRoot.Position - TRoot.Position).Magnitude)
        local BodyPos = GetTargetBodyPos(TChar)
        if BodyPos then
            AboveDist = string.format("%.1f", (MyRoot.Position - (BodyPos + Vector3.new(0, StompHeight, 0))).Magnitude)
        end
    end
    local StompCond = (AutoStomp and Health > 0 and Health < StompHealthThreshold and Rag) and "YES" or "NO"
    DebugLabel.Text = table.concat({
        "Target: " .. DisplayNameOf(Target),
        string.format("HP: %.1f  Rag: %s", Health, tostring(Rag)),
        "StompCond (HP<4): " .. StompCond,
        string.format("Dist: %s  Above: %s", Dist, AboveDist),
        string.format("IsStomping: %s  Firing: %s  OnTarget: %s",
            tostring(IsStomping), tostring(StompFiring), tostring(IsOnTarget)),
    }, "\n")
end

task.spawn(function()
    while true do
        task.wait(0.25)
        pcall(UpdateDebugLabel)
    end
end)

UpdateToggleVisual()
UpdateBuyPanVisual()
UpdateStompVisual()
UpdateHandAttackVisual()
UpdatePanAttackVisual()
