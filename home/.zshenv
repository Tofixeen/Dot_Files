# Not read when /etc/zsh/zshenv has set ZDOTDIR; then .zprofile and .zshrc set the PATH
export PATH="$HOME/.local/bin:$HOME/.local/bin/undo:$PATH"
export ZDOTDIR="$HOME/.config/zsh"
