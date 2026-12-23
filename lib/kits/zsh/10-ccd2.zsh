# Sourced by ~/.zshrc (zsh kit, /etc/ccd2/zshrc.d): interactive ccd setup.

# Override user segment content to show CONTAINER_NAME
POWERLEVEL9K_USER_CONTENT_EXPANSION='${CONTAINER_NAME:-${USER}}'

# Window title: CONTAINER_NAME@hostname:full_path
function set_window_title() {
print -Pn "\e]2;${CONTAINER_NAME:-node}@%m:%~\a"
}
add-zsh-hook precmd set_window_title

# History in the per-project volume: written after each command,
# but not mixed live between parallel sessions (oh-my-zsh sets share_history).
# Not exported: bash writes another format to its own file. Commands starting
# with a space (e.g. holding a secret) are not recorded.
HISTFILE=/commandhistory/.zsh_history
unsetopt share_history
setopt inc_append_history hist_ignore_space
