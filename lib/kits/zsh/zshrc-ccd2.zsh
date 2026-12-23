# Appended to /home/node/.zshrc by the zsh kit: kits drop
# interactive setup as *.zsh files into /etc/ccd2/zshrc.d, sourced here in
# sorted order ((N): no error when there are none).
for ccd2_zshrc in /etc/ccd2/zshrc.d/*.zsh(N); do
    source "$ccd2_zshrc"
done
unset ccd2_zshrc
# NOTE: keep a command that returns 0 as the last statement of .zshrc. With a
# non-zero $? (e.g. a snippet ending in a false test), powerlevel10k draws an
# error marker at the first prompt, and an immediate Ctrl-D exits the
# container with that code (ccd/podman then report it).
:
