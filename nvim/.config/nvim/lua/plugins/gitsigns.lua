-- ~/.config/nvim/lua/plugins/gitsigns.lua

local function relative_time(timestamp)
  local days = math.floor(math.max(0, os.time() - timestamp) / 86400)

  if days < 1 then
    return "Today"
  elseif days == 1 then
    return "1 day ago"
  elseif days < 7 then
    return days .. " days ago"
  elseif days < 30 then
    local weeks = math.floor(days / 7)
    return string.format("%d week%s ago", weeks, weeks == 1 and "" or "s")
  elseif days < 365 then
    local months = math.floor(days / 30)
    return string.format("%d month%s ago", months, months == 1 and "" or "s")
  end

  local years = math.floor(days / 365)
  local months = math.floor((days % 365) / 30)

  if months == 0 then
    return string.format("%d year%s ago", years, years == 1 and "" or "s")
  end

  return string.format("%d year%s %d month%s ago", years, years == 1 and "" or "s", months, months == 1 and "" or "s")
end

-- Cache: sha -> { title, number } or false (not found)
local pr_cache = {}

local function fetch_pr_async(sha, on_done)
  if pr_cache[sha] ~= nil then
    on_done(pr_cache[sha])
    return
  end
  -- Mark in-flight so concurrent calls don't double-fetch
  pr_cache[sha] = false
  vim.system(
    { "gh", "pr", "list", "--search", sha, "--state", "merged", "--limit", "1", "--json", "number,title" },
    { text = true },
    function(result)
      if result.code == 0 and result.stdout and result.stdout ~= "" then
        local ok, data = pcall(vim.json.decode, result.stdout)
        if ok and data and data[1] then
          pr_cache[sha] = { title = data[1].title, number = data[1].number }
        end
      end
      vim.schedule(on_done)
    end
  )
end

return {
  {
    "lewis6991/gitsigns.nvim",

    opts = function(_, opts)
      opts.current_line_blame = false

      opts.current_line_blame_opts = {
        virt_text = true,
        virt_text_pos = "eol",
        delay = 0,
        ignore_whitespace = true,
      }

      opts.current_line_blame_formatter = function(_, blame_info)
        if not blame_info.author then
          return {}
        end

        local base = string.format("  %s, %s", blame_info.author, relative_time(blame_info.author_time))
        local sha = blame_info.sha

        local pr = pr_cache[sha]
        if pr and pr.title then
          base = base .. string.format(" · %s (#%d)", pr.title, pr.number)
        elseif pr == nil then
          -- Kick off async fetch; gitsigns will re-call formatter after refresh
          fetch_pr_async(sha, function()
            require("gitsigns").refresh()
          end)
        end

        return {
          { base, "Comment" },
        }
      end

      return opts
    end,

    keys = {
      {
        "<leader>ghi",
        function()
          require("gitsigns").toggle_current_line_blame()
        end,
        desc = "Toggle Inline Git Blame",
      },
    },
  },
}
