require("config.set")
require("config.lazy")
require("config.remap")
require("config.spell")
require("config.checkbox")
if not require("config.platform").is_windows then
    require("config.gnupg")
    require("config.az_env").setup()
end
require("config.utils")
vim.cmd("source " .. vim.fn.stdpath("config") .. "/lua/config/xxd.vimrc")
