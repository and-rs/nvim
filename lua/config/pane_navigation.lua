local tmux = vim.fn.exepath("tmux")
local directions = {
    h = { label = "left", flag = "-L", edge = "pane_at_left" },
    j = { label = "down", flag = "-D", edge = "pane_at_bottom" },
    k = { label = "up", flag = "-U", edge = "pane_at_top" },
    l = { label = "right", flag = "-R", edge = "pane_at_right" },
}

local function pane_action(action, direction, skip_if)
    local pane = vim.env.TMUX_PANE
    if tmux == "" or not vim.env.TMUX or not pane or not pane:match("^%%%d+$") then
        return
    end
    local command = ("%s -t %s %s"):format(action, pane, directions[direction].flag)
    vim.system({ tmux, "if-shell", "-F", "-t", pane, "#{" .. skip_if .. "}", "", command }, {
        cwd = vim.fn.getcwd(),
    })
end

local function has_neighbor(direction)
    local current = vim.api.nvim_get_current_win()
    local position = vim.api.nvim_win_get_position(current)
    local row, col = position[1], position[2]
    local width = vim.api.nvim_win_get_width(current)
    local height = vim.api.nvim_win_get_height(current)

    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if win ~= current and vim.api.nvim_win_get_config(win).relative == "" then
            local other_position = vim.api.nvim_win_get_position(win)
            local other_row, other_col = other_position[1], other_position[2]
            local other_width = vim.api.nvim_win_get_width(win)
            local other_height = vim.api.nvim_win_get_height(win)
            local rows_overlap = other_row < row + height and row < other_row + other_height
            local cols_overlap = other_col < col + width and col < other_col + other_width

            if
                (direction == "h" and rows_overlap and other_col + other_width + 1 == col)
                or (direction == "l" and rows_overlap and other_col == col + width + 1)
                or (direction == "k" and cols_overlap and other_row + other_height + 1 == row)
                or (direction == "j" and cols_overlap and other_row == row + height + 1)
            then
                return true
            end
        end
    end
    return false
end

local function navigate(direction)
    if vim.fn.getcmdwintype() ~= "" then
        return
    end
    local current = vim.api.nvim_get_current_win()
    if vim.api.nvim_win_get_config(current).relative == "" then
        vim.cmd("wincmd " .. direction)
        if vim.api.nvim_get_current_win() ~= current then
            return
        end
    end
    pane_action("select-pane", direction, directions[direction].edge)
end

local function resize(direction)
    if has_neighbor(direction) then
        local axis = (direction == "h" or direction == "l") and "vertical " or ""
        vim.cmd(axis .. "resize +1")
    else
        pane_action("resize-pane", direction, "window_zoomed_flag")
    end
end

for _, direction in ipairs({ "h", "j", "k", "l" }) do
    vim.keymap.set("n", "<C-" .. direction .. ">", function()
        navigate(direction)
    end, { desc = "Move focus " .. directions[direction].label })
    vim.keymap.set("n", "<A-" .. direction .. ">", function()
        resize(direction)
    end, { desc = "Resize " .. directions[direction].label })
end
