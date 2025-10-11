--- Test for diff window reuse behavior on deny
describe("diff reuse_window deny behavior", function()
  local diff, api, fn

  before_each(function()
    -- Mock vim API functions
    api = {
      nvim_create_augroup = function()
        return 1
      end,
      nvim_create_autocmd = function()
        return 1
      end,
      nvim_del_autocmd = function() end,
      nvim_get_current_tabpage = function()
        return 1
      end,
      nvim_get_current_win = function()
        return 1
      end,
      nvim_get_current_buf = function()
        return 1
      end,
      nvim_set_current_win = function() end,
      nvim_set_current_tabpage = function() end,
      nvim_list_wins = function()
        return { 1 }
      end,
      nvim_list_bufs = function()
        return { 1, 2 }
      end,
      nvim_win_get_buf = function(win)
        if win == 1 then
          return 1 -- Original buffer
        end
        return 2
      end,
      nvim_win_set_buf = function() end,
      nvim_win_is_valid = function()
        return true
      end,
      nvim_buf_is_valid = function()
        return true
      end,
      nvim_buf_is_loaded = function()
        return true
      end,
      nvim_buf_get_name = function(buf)
        if buf == 1 then
          return "/tmp/original.txt"
        elseif buf == 2 then
          return "/tmp/test.txt"
        end
        return ""
      end,
      nvim_buf_get_option = function(buf, opt)
        if opt == "modified" then
          return false
        elseif opt == "buftype" then
          return ""
        elseif opt == "filetype" then
          return "text"
        end
        return nil
      end,
      nvim_buf_set_option = function() end,
      nvim_buf_set_name = function() end,
      nvim_buf_set_lines = function() end,
      nvim_buf_get_lines = function()
        return { "line1", "line2" }
      end,
      nvim_buf_delete = function() end,
      nvim_create_buf = function()
        return 3 -- New buffer for proposed changes
      end,
      nvim_win_get_config = function()
        return { relative = "" }
      end,
      nvim_win_close = function() end,
      nvim_win_call = function(_, callback)
        callback()
      end,
      nvim_win_get_cursor = function()
        return { 1, 0 }
      end,
      nvim_get_option_value = function()
        return false
      end,
      nvim_set_option_value = function() end,
      nvim_tabpage_is_valid = function()
        return true
      end,
    }

    fn = {
      filereadable = function(path)
        if path == "/tmp/test.txt" then
          return 1
        end
        return 0
      end,
      bufnr = function()
        return 1
      end,
      fnamemodify = function(path, mod)
        if mod == ":t" then
          return "test.txt"
        end
        return path
      end,
      fnameescape = function(path)
        return path
      end,
      tempname = function()
        return "/tmp/tmp123"
      end,
      mkdir = function()
        return 1
      end,
      stdpath = function()
        return "/tmp"
      end,
      localtime = function()
        return 1234567890
      end,
    }

    local json = {
      encode = function(data)
        return vim.inspect(data)
      end,
      decode = function()
        return {}
      end,
    }

    local log = {
      levels = {
        DEBUG = 0,
        INFO = 1,
        WARN = 2,
        ERROR = 3,
      },
    }

    local fs = {
      remove = function() end,
    }

    local schedule = function(callback)
      callback()
    end

    local loop = {}

    local cmd = function() end

    local notify = function() end

    _G.vim = {
      api = api,
      fn = fn,
      json = json,
      log = log,
      fs = fs,
      schedule = schedule,
      loop = loop,
      cmd = cmd,
      notify = notify,
      split = function(str, sep)
        local result = {}
        for match in (str .. sep):gmatch("(.-)" .. sep) do
          table.insert(result, match)
        end
        return result
      end,
      inspect = function(data)
        return tostring(data)
      end,
      b = {},
      o = { columns = 100 },
    }

    -- Mock logger
    package.loaded["claudecode.logger"] = {
      debug = function() end,
      info = function() end,
      warn = function() end,
      error = function() end,
    }

    -- Mock config
    package.loaded["claudecode.config"] = {
      get_config = function()
        return {
          diff_opts = {
            reuse_window_for_diffs = true,
            layout = "vertical",
          },
          terminal = {},
        }
      end,
    }

    -- Unload diff module to get fresh state
    package.loaded["claudecode.diff"] = nil
    diff = require("claudecode.diff")

    -- Setup with reuse_window enabled
    diff.setup({
      diff_opts = {
        reuse_window_for_diffs = true,
        layout = "vertical",
      },
      terminal = {},
    })
  end)

  after_each(function()
    package.loaded["claudecode.diff"] = nil
    package.loaded["claudecode.logger"] = nil
    package.loaded["claudecode.config"] = nil
  end)

  it("should restore previous buffer when denying diff with reuse_window enabled", function()
    local win_set_buf_called = false
    local restored_buffer = nil

    -- Track window buffer changes
    api.nvim_win_set_buf = function(win, buf)
      win_set_buf_called = true
      restored_buffer = buf
    end

    -- Simulate diff creation in a coroutine context
    local co = coroutine.create(function()
      diff.open_diff_blocking("/tmp/test.txt", "/tmp/test.txt", "new content", "test_diff")
    end)

    -- Store mock resolution callback
    _G.claude_deferred_responses = { [tostring(co)] = function() end }

    -- Resume coroutine to start diff
    local success, err = coroutine.resume(co)
    assert.is_true(success, "Coroutine should start successfully: " .. tostring(err))

    -- Get active diffs to verify state
    local active_diffs = diff._get_active_diffs()
    local diff_data = active_diffs["test_diff"]

    assert.is_not_nil(diff_data, "Diff should be registered")
    assert.is_not_nil(diff_data.previous_buffer_in_window, "Previous buffer should be tracked")
    assert.equal(1, diff_data.previous_buffer_in_window, "Previous buffer should be buffer 1")

    -- Deny the diff
    diff._resolve_diff_as_rejected("test_diff")

    -- Cleanup the diff (this is where the bug was)
    diff._cleanup_diff_state("test_diff", "test")

    -- Verify that the previous buffer was restored
    assert.is_true(win_set_buf_called, "nvim_win_set_buf should be called to restore buffer")
    assert.equal(1, restored_buffer, "Original buffer should be restored")
  end)

  it("should not try to restore buffer if previous buffer is nil", function()
    local win_set_buf_call_count = 0

    -- Track window buffer changes
    api.nvim_win_set_buf = function()
      win_set_buf_call_count = win_set_buf_call_count + 1
    end

    -- Force previous_buffer_in_window to be nil
    api.nvim_win_get_buf = function()
      return nil
    end

    -- Simulate diff creation
    local co = coroutine.create(function()
      diff.open_diff_blocking("/tmp/test.txt", "/tmp/test.txt", "new content", "test_diff2")
    end)

    _G.claude_deferred_responses = { [tostring(co)] = function() end }

    local success, err = coroutine.resume(co)
    assert.is_true(success, "Coroutine should start: " .. tostring(err))

    -- Deny and cleanup
    diff._resolve_diff_as_rejected("test_diff2")
    diff._cleanup_diff_state("test_diff2", "test")

    -- Since previous_buffer_in_window is nil, we shouldn't try to restore
    -- The function should still work without errors
  end)

  it("should close window when split mode was used (original_window_created_by_plugin)", function()
    local win_close_called = false

    -- Mock with split mode behavior
    diff.setup({
      diff_opts = {
        reuse_window_for_diffs = false, -- This forces split mode
        layout = "vertical",
      },
      terminal = {},
    })

    api.nvim_win_close = function()
      win_close_called = true
    end

    -- Simulate diff creation
    local co = coroutine.create(function()
      diff.open_diff_blocking("/tmp/test.txt", "/tmp/test.txt", "new content", "test_diff3")
    end)

    _G.claude_deferred_responses = { [tostring(co)] = function() end }

    local success, err = coroutine.resume(co)
    assert.is_true(success, "Coroutine should start: " .. tostring(err))

    -- Deny and cleanup
    diff._resolve_diff_as_rejected("test_diff3")
    diff._cleanup_diff_state("test_diff3", "test")

    -- In split mode, we should close the window, not restore buffer
    assert.is_true(win_close_called, "Window should be closed in split mode")
  end)
end)
