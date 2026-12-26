-- ============================================================
-- SKILL CHECK TEST PANEL (STANDALONE)
-- Tanpa hub. Logic auto skill check generator disalin dari hub
-- (mode Legit / Normal / Instant). Tuning Center & Half bisa diubah dari panel.
-- ============================================================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local VIM = game:GetService("VirtualInputManager")
local CoreGui = game:GetService("CoreGui")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")

local GUI_NAME = "HanxSkillCheck_TestGui"
local GUI_NAMES = { "SkillCheckPromptGui", "SkillCheckPromptGui-con" }
local ACTION_PATHS = { "Survivor.Controls.action", "Survivor-mob.Controls.action" }
local TOUCH_ID = 8822
local MODES = { "Legit", "Normal", "Instant" }

local CFG = {
	Enabled = false,
	Mode = "Legit",
	Center = 113,      -- offset dari Goal ke tengah zona putih (derajat)
	Half = 7,          -- setengah lebar zona putih (derajat)
	TriggerDelay = 0.035,
}

local ST = {
	Busy = false,
	PrevRot = nil,
	LastTrigger = 0,
	InstantPrompt = nil,
	InstantFired = false,
	rootCache = nil,
	rootAt = 0,
	Count = 0,
	InZone = false,
	LineRot = nil,
	GoalRot = nil,
	CheckState = "none",
}

local logLines = {}
local function pushLog(msg)
	table.insert(logLines, 1, os.date("%H:%M:%S") .. "  " .. msg)
	while #logLines > 5 do table.remove(logLines) end
end

-- tangkap semua output console (print/warn/error) supaya ikut tersalin
local LogService = game:GetService("LogService")
local consoleLines = {}
LogService.MessageOut:Connect(function(msg, msgType)
	local tname = msgType and msgType.Name or "?"
	table.insert(consoleLines, os.date("%H:%M:%S") .. " [" .. tname .. "] " .. tostring(msg))
	while #consoleLines > 40 do table.remove(consoleLines, 1) end
end)

local function wrap(x)
	return ((x + 180) % 360) - 180
end

local function inArc(x, a, b)
	if a > b then
		return x >= a or x <= b
	end
	return x >= a and x <= b
end

-- true kalau jarum menyeberang target di frame ini (dengan step < 120 derajat)
local function crossed(prev, cur, target)
	local step = wrap(cur - prev)
	if math.abs(step) >= 120 then return false end
	local d = wrap(target - prev)
	if step >= 0 then
		return d >= 0 and d <= step
	end
	return d <= 0 and d >= step
end

local function getRoot()
	local root = ST.rootCache
	if root and root.Parent then return root end
	local now = os.clock()
	if now - ST.rootAt < 0.5 then return nil end
	ST.rootAt = now
	ST.rootCache = nil
	for _, gn in ipairs(GUI_NAMES) do
		local r = PG:FindFirstChild(gn) or PG:FindFirstChild(gn, true)
		if r then
			ST.rootCache = r
			return r
		end
	end
	return nil
end

local function getCheck()
	local root = getRoot()
	if not root or root.Enabled == false then return nil end
	local chk = root:FindFirstChild("Check") or root:FindFirstChild("Check", true)
	if chk and chk.Visible then return chk end
	return nil
end

-- prompt trap punya frame sendiri; panel ini tidak menyentuhnya
local function isTrapCheck(chk)
	local tp = chk:FindFirstChild("TrapPerfect", true)
	local tg = chk:FindFirstChild("TrapGoal", true)
	if tp and tp:IsA("GuiObject") and tp.Visible then return true end
	if tg and tg:IsA("GuiObject") and tg.Visible then return true end
	return false
end

local function pressSpace()
	task.spawn(function()
		pcall(function()
			VIM:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
			task.wait(0.01)
			VIM:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
		end)
	end)
end

local function findAction()
	for _, path in ipairs(ACTION_PATHS) do
		local cur = PG
		for seg in string.gmatch(path, "[^%.]+") do
			cur = cur and cur:FindFirstChild(seg)
		end
		if cur and cur:IsA("GuiObject") then
			return cur
		end
	end
	return nil
end

local function touchAction()
	local btnObj = findAction()
	if not btnObj then
		pushLog("touch: tombol action ga ada")
		return false
	end
	local p, sz = btnObj.AbsolutePosition, btnObj.AbsoluteSize
	local i = GuiService:GetGuiInset()
	local cx, cy = p.X + sz.X / 2 + i.X, p.Y + sz.Y / 2 + i.Y
	pcall(function()
		VIM:SendTouchEvent(TOUCH_ID, 0, cx, cy)
		task.wait(0.01)
		VIM:SendTouchEvent(TOUCH_ID, 2, cx, cy)
	end)
	return true
end

local function getActionButton()
	return findAction()
end

local function click()
	pressSpace()
end

local function fireInstant(line, snapRot)
	local now = os.clock()
	if now - ST.LastTrigger < CFG.TriggerDelay then return false end
	ST.LastTrigger = now
	if snapRot and line and line.Parent then line.Rotation = snapRot end
	local action = getActionButton()
	if action and action.Parent then
		if typeof(firesignal) == "function" then
			pcall(firesignal, action.MouseButton1Down)
		elseif action:IsA("GuiButton") then
			pcall(function() action:Activate() end)
		end
	end
	pressSpace()
	return true
end

local function trigger(label)
	ST.Busy = true
	ST.Count = ST.Count + 1
	pushLog(label .. " #" .. ST.Count)
	task.spawn(function()
		click()
		task.wait(0.05)
		ST.Busy = false
	end)
end

-- hook FireServer untuk mode Instant (dari hub): fail diblok, hasil dipaksa sukses
local instantHooked = false
local function installInstantHook()
	if instantHooked then return end
	if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" or type(newcclosure) ~= "function" then return end
	instantHooked = true
	pcall(function()
		local oldNamecall
		oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
			local method = getnamecallmethod()
			if method == "FireServer" and not (type(checkcaller) == "function" and checkcaller()) and CFG.Enabled and CFG.Mode == "Instant" then
				local okN, rName = pcall(function() return self.Name end)
				if okN then
					if rName == "SkillCheckFailEvent" then
						local parent = self.Parent
						local valid = parent and (parent:FindFirstChild("Skillcheckvalidated") or parent:FindFirstChild("SkillCheckResultEvent"))
						if valid then
							if setnamecallmethod then pcall(setnamecallmethod, method) end
							return oldNamecall(valid, true)
						end
						return nil
					elseif rName == "SkillCheckResultEvent" or rName == "Skillcheckvalidated" then
						local args = { ... }
						args[1] = true
						if setnamecallmethod then pcall(setnamecallmethod, method) end
						return oldNamecall(self, table.unpack(args))
					end
				end
			end
			return oldNamecall(self, ...)
		end))
	end)
end

-- ===== loop utama =====
RunService.RenderStepped:Connect(function(dt)
	pcall(function()
		local chk = getCheck()
		if not chk then
			ST.CheckState = "none"
			ST.PrevRot = nil
			ST.InstantPrompt = nil
			ST.InstantFired = false
			ST.Busy = false
			ST.InZone = false
			ST.LineRot = nil
			ST.GoalRot = nil
			return
		end
		if isTrapCheck(chk) then
			ST.CheckState = "trap (dilewati)"
			return
		end

		local line = chk:FindFirstChild("Line", true)
		local goal = chk:FindFirstChild("Goal", true)
		if not line or not goal then
			ST.CheckState = "Line/Goal ga ketemu"
			return
		end

		local lr = line.Rotation % 360
		local gr = goal.Rotation % 360
		local center = (gr + CFG.Center) % 360
		local sR = (gr + CFG.Center - CFG.Half) % 360
		local eR = (gr + CFG.Center + CFG.Half) % 360

		ST.LineRot = line.Rotation
		ST.GoalRot = goal.Rotation
		ST.InZone = inArc(lr, sR, eR)
		ST.CheckState = ST.InZone and "IN ZONE" or "di luar zona"

		if not CFG.Enabled then
			ST.PrevRot = lr
			return
		end

		if CFG.Mode == "Instant" then
			installInstantHook()
			if ST.InstantPrompt ~= chk then
				ST.InstantPrompt = chk
				ST.InstantFired = false
				ST.Busy = false
			end
			line.Rotation = center
			if ST.InstantFired or ST.Busy then return end
			ST.Busy = true
			ST.InstantFired = true
			task.spawn(function()
				for _ = 1, 2 do RunService.RenderStepped:Wait() end
				if not (CFG.Enabled and CFG.Mode == "Instant") then
					ST.Busy = false
					return
				end
				pcall(function()
					if line.Parent then line.Rotation = center end
				end)
				fireInstant(line, center)
				pcall(click)
				pushLog("instant snap")
				task.delay(0.12, function() ST.Busy = false end)
			end)
			return
		end

		local prev = ST.PrevRot
		ST.PrevRot = lr
		if ST.Busy then return end

		if CFG.Mode == "Legit" then
			local hit = inArc(lr, sR, eR)
			if not hit and prev and dt and dt > 0 then
				hit = crossed(prev, lr, center)
			end
			if hit then trigger("legit") end
		else
			-- Normal: tekan di tepi zona putih, bukan tengahnya
			local dir = 1
			if prev then
				if wrap(lr - prev) < 0 then dir = -1 end
			elseif line.Rotation >= 180 then
				dir = -1
			end
			local edge = CFG.Half + 0.5
			local win = (gr + CFG.Center + (dir >= 0 and edge or -edge)) % 360
			local hit = math.abs(wrap(lr - win)) <= 2.2
			if not hit and prev and dt and dt > 0 then
				hit = crossed(prev, lr, win)
			end
			if hit then trigger("normal") end
		end
	end)
end)

-- ===== GUI =====
local C = {
	bg = Color3.fromRGB(16, 14, 30),
	card = Color3.fromRGB(28, 25, 50),
	row = Color3.fromRGB(36, 32, 62),
	stroke = Color3.fromRGB(150, 138, 230),
	text = Color3.fromRGB(245, 245, 255),
	muted = Color3.fromRGB(150, 148, 184),
	ok = Color3.fromRGB(110, 240, 195),
	bad = Color3.fromRGB(255, 120, 120),
	btn = Color3.fromRGB(52, 47, 88),
	dark = Color3.fromRGB(14, 12, 28),
}

local function getContainer()
	local okH, h = pcall(function()
		if type(gethui) == "function" then return gethui() end
	end)
	if okH and h then return h end
	return CoreGui
end

local container = getContainer()
for _, c in ipairs({ container, PG }) do
	pcall(function()
		local old = c:FindFirstChild(GUI_NAME)
		if old then old:Destroy() end
	end)
end

local gui = Instance.new("ScreenGui")
gui.Name = GUI_NAME
gui.ResetOnSpawn = false
gui.DisplayOrder = 999
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local okP = pcall(function() gui.Parent = container end)
if not okP or not gui.Parent then gui.Parent = PG end

local PANEL_W, PANEL_H = 300, 452
local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
panel.AnchorPoint = Vector2.new(0, 0.5)
panel.Position = UDim2.new(0, 12, 0.5, 0)
panel.BackgroundColor3 = C.bg
panel.BackgroundTransparency = 0.04
panel.BorderSizePixel = 0
panel.Parent = gui
local panelScale = Instance.new("UIScale")
panelScale.Parent = panel
local function fitPanel()
	local cam = workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	if vp.X < 1 or vp.Y < 1 then return end
	panelScale.Scale = math.clamp(math.min((vp.Y - 60) / PANEL_H, vp.X * 0.45 / PANEL_W), 0.55, 1)
end
fitPanel()
if workspace.CurrentCamera then
	local sc = workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitPanel)
	gui.Destroying:Connect(function() sc:Disconnect() end)
end
local pc = Instance.new("UICorner"); pc.CornerRadius = UDim.new(0, 16); pc.Parent = panel
local ps = Instance.new("UIStroke"); ps.Color = C.stroke; ps.Transparency = 0.35; ps.Parent = panel

local function label(parent, pos, size, text, font, textSize, color)
	local l = Instance.new("TextLabel")
	l.Position = pos
	l.Size = size
	l.BackgroundTransparency = 1
	l.Font = font
	l.TextSize = textSize
	l.TextColor3 = color
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Text = text
	l.Parent = parent
	return l
end

local function btn(parent, pos, size, text, color)
	local b = Instance.new("TextButton")
	b.Position = pos
	b.Size = size
	b.BackgroundColor3 = color or C.btn
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamBold
	b.TextSize = 11
	b.TextColor3 = C.text
	b.Text = text
	b.Parent = parent
	local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = b
	return b
end

local title = label(panel, UDim2.fromOffset(14, 8), UDim2.new(1, -60, 0, 28), "SKILL CHECK TEST v7", Enum.Font.GothamBold, 14, C.text)
local closeBtn = btn(panel, UDim2.new(1, -38, 0, 10), UDim2.fromOffset(28, 22), "X", Color3.fromRGB(90, 30, 40))

do
	local dragging, dragStart, startPos = false, nil, nil
	title.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			startPos = panel.Position
		end
	end)
	local mc = UIS.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - dragStart
			panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
	local ec = UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	gui.Destroying:Connect(function() mc:Disconnect(); ec:Disconnect() end)
end

-- baris kontrol
local enableBtn = btn(panel, UDim2.fromOffset(14, 44), UDim2.new(1, -28, 0, 30), "AUTO: OFF", C.btn)
local modeBtn = btn(panel, UDim2.fromOffset(14, 80), UDim2.new(1, -28, 0, 30), "MODE: Legit", C.btn)

local centerRow = label(panel, UDim2.fromOffset(14, 120), UDim2.new(1, -110, 0, 22), "", Enum.Font.GothamMedium, 11, C.text)
local centerMinus = btn(panel, UDim2.new(1, -78, 0, 120), UDim2.fromOffset(28, 22), "-", nil)
local centerPlus = btn(panel, UDim2.new(1, -44, 0, 120), UDim2.fromOffset(28, 22), "+", nil)

local halfRow = label(panel, UDim2.fromOffset(14, 148), UDim2.new(1, -110, 0, 22), "", Enum.Font.GothamMedium, 11, C.text)
local halfMinus = btn(panel, UDim2.new(1, -78, 0, 148), UDim2.fromOffset(28, 22), "-", nil)
local halfPlus = btn(panel, UDim2.new(1, -44, 0, 148), UDim2.fromOffset(28, 22), "+", nil)

-- readout
local readCard = Instance.new("Frame")
readCard.Position = UDim2.fromOffset(12, 182)
readCard.Size = UDim2.new(1, -24, 0, 110)
readCard.BackgroundColor3 = C.card
readCard.BorderSizePixel = 0
readCard.Parent = panel
local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(0, 12); rc.Parent = readCard

local stateLbl = label(readCard, UDim2.fromOffset(12, 8), UDim2.new(1, -24, 0, 18), "", Enum.Font.GothamBold, 12, C.text)
local lineLbl = label(readCard, UDim2.fromOffset(12, 30), UDim2.new(1, -24, 0, 16), "", Enum.Font.Code, 11, C.muted)
local goalLbl = label(readCard, UDim2.fromOffset(12, 48), UDim2.new(1, -24, 0, 16), "", Enum.Font.Code, 11, C.muted)
local zoneLbl = label(readCard, UDim2.fromOffset(12, 66), UDim2.new(1, -24, 0, 16), "", Enum.Font.Code, 11, C.muted)
local countLbl = label(readCard, UDim2.fromOffset(12, 86), UDim2.new(1, -24, 0, 16), "", Enum.Font.Code, 11, C.muted)

local logBox = label(panel, UDim2.fromOffset(14, 302), UDim2.new(1, -28, 0, 74), "", Enum.Font.Code, 10, C.muted)
logBox.TextYAlignment = Enum.TextYAlignment.Top

local dumpBtn = btn(panel, UDim2.fromOffset(14, 384), UDim2.fromOffset(130, 24), "SALIN DATA", nil)
local resetBtn = btn(panel, UDim2.fromOffset(152, 384), UDim2.fromOffset(134, 24), "RESET HITUNG", nil)
local tapBtn = btn(panel, UDim2.fromOffset(14, 416), UDim2.new(1, -28, 0, 24), "TEST TAP (cek input, tanpa zona)", Color3.fromRGB(70, 90, 140))

-- kotak teks data: bisa ditekan lama lalu disalin di HP
local copyFrame = Instance.new("Frame")
copyFrame.Size = UDim2.new(1, -16, 1, -16)
copyFrame.Position = UDim2.fromOffset(8, 8)
copyFrame.BackgroundColor3 = C.dark
copyFrame.BorderSizePixel = 0
copyFrame.Visible = false
copyFrame.ZIndex = 5
copyFrame.Parent = panel
local cfc = Instance.new("UICorner"); cfc.CornerRadius = UDim.new(0, 12); cfc.Parent = copyFrame
local copyTitle = label(copyFrame, UDim2.fromOffset(10, 8), UDim2.new(1, -80, 0, 24), "DATA DETEKSI (tekan lama lalu Salin)", Enum.Font.GothamBold, 11, C.text)
copyTitle.ZIndex = 6
local copyClose = btn(copyFrame, UDim2.new(1, -66, 0, 8), UDim2.fromOffset(56, 24), "TUTUP", nil)
copyClose.ZIndex = 6
local copyBox = Instance.new("TextBox")
copyBox.Position = UDim2.fromOffset(8, 40)
copyBox.Size = UDim2.new(1, -16, 1, -48)
copyBox.BackgroundColor3 = C.card
copyBox.BorderSizePixel = 0
copyBox.MultiLine = true
copyBox.ClearTextOnFocus = false
copyBox.TextEditable = true
copyBox.TextWrapped = false
copyBox.TextXAlignment = Enum.TextXAlignment.Left
copyBox.TextYAlignment = Enum.TextYAlignment.Top
copyBox.Font = Enum.Font.Code
copyBox.TextSize = 10
copyBox.TextColor3 = C.text
copyBox.Text = ""
copyBox.ZIndex = 6
copyBox.Parent = copyFrame

local function refreshButtons()
	enableBtn.Text = CFG.Enabled and "AUTO: ON" or "AUTO: OFF"
	enableBtn.BackgroundColor3 = CFG.Enabled and Color3.fromRGB(70, 120, 90) or C.btn
	modeBtn.Text = "MODE: " .. CFG.Mode
	centerRow.Text = string.format("Center: %d", CFG.Center)
	halfRow.Text = string.format("Half: %d", CFG.Half)
end

enableBtn.MouseButton1Click:Connect(function()
	CFG.Enabled = not CFG.Enabled
	ST.PrevRot = nil
	ST.Busy = false
	pushLog("auto " .. (CFG.Enabled and "ON" or "OFF"))
	refreshButtons()
end)

modeBtn.MouseButton1Click:Connect(function()
	local idx = 1
	for i, m in ipairs(MODES) do
		if m == CFG.Mode then idx = i end
	end
	CFG.Mode = MODES[(idx % #MODES) + 1]
	ST.PrevRot = nil
	ST.InstantPrompt = nil
	ST.InstantFired = false
	pushLog("mode " .. CFG.Mode)
	refreshButtons()
end)

centerMinus.MouseButton1Click:Connect(function() CFG.Center = (CFG.Center - 1) % 360; refreshButtons() end)
centerPlus.MouseButton1Click:Connect(function() CFG.Center = (CFG.Center + 1) % 360; refreshButtons() end)
halfMinus.MouseButton1Click:Connect(function() CFG.Half = math.max(1, CFG.Half - 1); refreshButtons() end)
halfPlus.MouseButton1Click:Connect(function() CFG.Half = math.min(30, CFG.Half + 1); refreshButtons() end)

tapBtn.MouseButton1Click:Connect(function()
	pushLog("test tap dikirim")
	click()
end)

resetBtn.MouseButton1Click:Connect(function()
	ST.Count = 0
	pushLog("hitung direset")
end)

local function buildDump()
	local out = {}
	local function add(x) table.insert(out, x) end
	add("ENV: " .. (UIS.TouchEnabled and "touch" or "pc"))
	add(string.format("CFG: enabled=%s mode=%s center=%s half=%s", tostring(CFG.Enabled), CFG.Mode, tostring(CFG.Center), tostring(CFG.Half)))
	add("STATE: " .. tostring(ST.CheckState) .. " | count=" .. tostring(ST.Count))
	add("LINE rot: " .. tostring(ST.LineRot) .. " | GOAL rot: " .. tostring(ST.GoalRot))
	local root = getRoot()
	add("ROOT: " .. (root and root:GetFullName() or "nil"))
	local chk = root and (root:FindFirstChild("Check") or root:FindFirstChild("Check", true))
	add("CHECK visible: " .. tostring(chk and chk.Visible))
	if chk then
		for _, d in ipairs(chk:GetDescendants()) do
			if d:IsA("GuiObject") then
				add(d:GetFullName() .. " | rot=" .. tostring(d.Rotation) .. " | vis=" .. tostring(d.Visible) .. " | size=" .. tostring(d.Size))
			end
		end
	end
	add("GUI CANDIDATES:")
	local n = 0
	for _, d in ipairs(PG:GetDescendants()) do
		if n >= 30 then break end
		local low = string.lower(d.Name)
		if d:IsA("GuiObject") and (string.find(low, "action") or string.find(low, "check") or string.find(low, "mob") or string.find(low, "control")) then
			n = n + 1
			add(d:GetFullName() .. " | vis=" .. tostring(d.Visible) .. " | cls=" .. d.ClassName)
		end
	end
	add("LOG:")
	for _, l in ipairs(logLines) do add(l) end
	add("CONSOLE:")
	for _, l in ipairs(consoleLines) do add(l) end
	return table.concat(out, "\n")
end

dumpBtn.MouseButton1Click:Connect(function()
	local text = buildDump()
	copyBox.Text = text
	copyFrame.Visible = true
	print("[SKILLCHECK DATA]\n" .. text)
	if type(setclipboard) == "function" then
		pcall(setclipboard, text)
	end
	pushLog("data siap disalin")
end)

copyClose.MouseButton1Click:Connect(function()
	copyFrame.Visible = false
end)

closeBtn.MouseButton1Click:Connect(function()
	gui:Destroy()
end)

refreshButtons()
pushLog("panel v7 siap")

local alive = true
gui.Destroying:Connect(function() alive = false end)

local acc = 0
RunService.Heartbeat:Connect(function(dt)
	if not alive or not gui.Parent then return end
	acc = acc + dt
	if acc < 0.1 then return end
	acc = 0
	stateLbl.Text = (CFG.Enabled and "" or "AUTO OFF - nyalain dulu | ") .. "CHECK: " .. ST.CheckState
	stateLbl.TextColor3 = ST.InZone and C.ok or C.text
	lineLbl.Text = ST.LineRot and string.format("Line rot: %.1f", ST.LineRot) or "Line rot: -"
	goalLbl.Text = ST.GoalRot and string.format("Goal rot: %.1f", ST.GoalRot) or "Goal rot: -"
	if ST.GoalRot then
		local gr = ST.GoalRot % 360
		zoneLbl.Text = string.format("Zona: %.1f - %.1f", (gr + CFG.Center - CFG.Half) % 360, (gr + CFG.Center + CFG.Half) % 360)
	else
		zoneLbl.Text = "Zona: -"
	end
	countLbl.Text = string.format("Tembakan: %d | auto %s", ST.Count, CFG.Enabled and "ON" or "OFF")
	logBox.Text = table.concat(logLines, "\n")
end)

print("[SKILLCHECK TEST v7] panel siap.")
