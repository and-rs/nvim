local zellij = vim.fn.exepath("zellij")
local directions = { h = "left", j = "down", k = "up", l = "right" }

local function in_zellij()
    return zellij ~= "" and vim.env.ZELLIJ ~= nil
end

local function action(...)
    if in_zellij() then
        vim.system({ zellij, "action", ... }, { text = true })
    end
end

local function has_neighbor(direction)
    local current = vim.api.nvim_get_current_win()
    local row, col = unpack(vim.api.nvim_win_get_position(current))
    local width = vim.api.nvim_win_get_width(current)
    local height = vim.api.nvim_win_get_height(current)

    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if win ~= current and vim.api.nvim_win_get_config(win).relative == "" then
            local other_row, other_col = unpack(vim.api.nvim_win_get_position(win))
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
    if vim.api.nvim_win_get_config(0).relative ~= "" then
        action("move-focus", directions[direction])
        return
    end

    local current = vim.api.nvim_get_current_win()
    vim.cmd("wincmd " .. direction)
    if vim.api.nvim_get_current_win() == current then
        action("move-focus", directions[direction])
    end
end

local function resize(direction)
    if has_neighbor(direction) then
        local axis = (direction == "h" or direction == "l") and "vertical " or ""
        vim.cmd(axis .. "resize +1")
    else
        action("resize", "increase", directions[direction])
    end
end

for _, direction in ipairs({ "h", "j", "k", "l" }) do
    vim.keymap.set("n", "<C-" .. direction .. ">", function()
        navigate(direction)
    end, { desc = "Move focus " .. directions[direction] })
    vim.keymap.set("n", "<A-" .. direction .. ">", function()
        resize(direction)
    end, { desc = "Resize " .. directions[direction] })
end
