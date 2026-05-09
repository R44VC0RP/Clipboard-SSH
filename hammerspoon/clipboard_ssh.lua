local M = {}

local activeTasks = {}
local home = os.getenv("HOME") or ""
local logPath = home .. "/Library/Logs/clipboard-ssh.log"

local defaults = {
  helper = home .. "/.local/bin/clipboard-ssh-image",
  mods = {"ctrl", "alt", "cmd"},
  key = "V",
  timeout = 30,
}

local function log(message)
  local file = io.open(logPath, "a")
  if file then
    file:write(os.date("%Y-%m-%d %H:%M:%S ") .. message .. "\n")
    file:close()
  end
end

local function join(list, separator)
  local parts = {}
  for _, value in ipairs(list) do
    table.insert(parts, value)
  end
  return table.concat(parts, separator)
end

function M.bind(options)
  options = options or {}

  local helper = options.helper or defaults.helper
  local mods = options.mods or defaults.mods
  local key = options.key or defaults.key
  local timeout = options.timeout or defaults.timeout

  hs.hotkey.bind(mods, key, function()
    hs.alert.show("clipboard-ssh: uploading image...")
    log("hotkey fired")

    local app = hs.application.frontmostApplication()
    local taskId = tostring(hs.timer.absoluteTime())
    local task
    local timer

    timer = hs.timer.doAfter(timeout, function()
      if task then
        task:terminate()
      end
      activeTasks[taskId] = nil
      log("task timed out")
      hs.alert.show("clipboard-ssh timed out")
    end)

    task = hs.task.new("/bin/bash", function(exitCode, stdOut, stdErr)
      if timer then
        timer:stop()
      end
      activeTasks[taskId] = nil

      log("task exit=" .. tostring(exitCode) .. " stdout=" .. tostring(stdOut) .. " stderr=" .. tostring(stdErr))

      if exitCode ~= 0 then
        hs.alert.show("clipboard-ssh failed")
        hs.notify.new({
          title = "clipboard-ssh",
          informativeText = stdErr ~= "" and stdErr or "Failed to upload clipboard image",
        }):send()
        return
      end

      local text = stdOut:gsub("%s+$", "")
      if text == "" then
        hs.alert.show("clipboard-ssh returned no path")
        return
      end

      hs.pasteboard.setContents(text)
      if app then
        app:activate()
      end
      hs.timer.doAfter(0.05, function()
        hs.eventtap.keyStroke({"cmd"}, "v")
        hs.alert.show("clipboard-ssh: pasted image path")
      end)
    end, {helper, "--stdout"})

    activeTasks[taskId] = task
    local ok = task:start()
    log("task start=" .. tostring(ok) .. " id=" .. taskId)

    if not ok then
      activeTasks[taskId] = nil
      timer:stop()
      hs.alert.show("clipboard-ssh failed to start")
    end
  end)

  hs.alert.show("clipboard-ssh: " .. join(mods, "+") .. "+" .. key)
end

return M
