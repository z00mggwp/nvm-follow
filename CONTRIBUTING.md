# Contributing

Bug reports are most useful with the output of `nvm-follow`, your shell and its version, and the line from the project file that was misread.

For a change: keep it in the one shell file, keep it working in bash 3.2 and zsh, add a test, and run `NVM_SRC=~/.nvm node --test test/*.test.js`.
