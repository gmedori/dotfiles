set -gx EDITOR "nvim"

fish_vi_key_bindings

#################################
#	ENVIRONMENT VARIABLES
#################################

set -gx FZF_DEFAULT_COMMAND 'rg --files --no-ignore --hidden --follow --glob "!.git/*"'
set -gx MANPAGER 'nvim +Man!'
set -gx THS_SOURCE_DIR "$HOME/Obsidian/gooseOS/The Honking Smith"
set -gx THS_SITE_DIR "$HOME/code/the-honking-smith-dot-com"


#################################
#	OTHER VARIABLES
#################################

set -gx FISH_FUNC_DIR ~/.config/fish/functions/

#################################
#	CUSTOM ALIASES
#################################

#Editing configs

alias vim    'nvim'

function __generate_config_edit_function --description "Generates a function that opens up the config file with a file browser in Neovim"
	set -l function_name $argv[1]
	set -l config_file $argv[2]
	set -l config_dir (normalize_path (dirname $config_file))
	set -l neovim_args ""
	if not test $config_dir -ef $HOME
		set neovim_args '+"Neotree show"'
	end

	set -l function_body "
	function $function_name
		pushd $config_dir
		nvim $config_file $neovim_args
		popd
	end
	"

	eval $function_body
end

__generate_config_edit_function evim	'~/.config/nvim/init.lua'
__generate_config_edit_function ebash   '~/.bash_profile'
__generate_config_edit_function efish   '~/.config/fish/config.fish'
__generate_config_edit_function efunc   "$FISH_FUNC_DIR"
__generate_config_edit_function etmux   '~/.tmux.conf'
__generate_config_edit_function egit    '~/.gitconfig'
__generate_config_edit_function ejj     '~/.config/jj/config.toml'
__generate_config_edit_function essh    '~/.ssh/config'
__generate_config_edit_function estar   '~/.config/starship.toml'
__generate_config_edit_function eghost  '~/.config/ghostty/config'
__generate_config_edit_function ework   '~/dotfiles/work_specific'

abbr rld     'source ~/.config/fish/config.fish'

#General
#alias ls  'ls -G'
#alias l   'ls -Flh'
#alias la  'ls -AFlh'
alias l    'eza --icons -s type'
alias la   'eza --icons -s type --all'
alias ll   'eza --long --icons -s type'
alias lla  'eza --long --icons -s type --all'
alias tree 'eza --icons -s type --tree'

abbr  cdc 'cd ~/code'
abbr  cds 'cd ~/scratchpad'
abbr  cdw 'cd ~/dotfiles/work_specific'
abbr  cdd 'cd ~/dotfiles'
abbr  cdr 'cd (git root)'

abbr cdsc 'cd ~/dotfiles/scripts'

abbr cl 'clear'

# System Info
alias show-path 'string join \n ">>> fish_user_paths" "" $fish_user_paths "" ">>> PATH" "" $PATH'

#FZF
alias fzf 'fzf --height=15 --reverse -m --bind ctrl-a:toggle-all'

#Tmux
abbr tml  'tmux list-session'
abbr tma  'tmux attach -t'
abbr tmn  'tmux new -s'
abbr tmnp 'tmux new -s (basename (pwd))'

#Git
abbr gs   'git status -s'
abbr gl   'git pull'
abbr glm  'git pull upstream main'
abbr gp   'git push'
abbr gf   'git fetch'
abbr ga   'git add'
abbr gaa  'git add --all; and git status -s'
abbr gc   'git commit -v'
abbr gcn  'git commit -v --no-verify'
abbr gca  'git commit --amend --date=now'
abbr gfc  'git commit -eF (git rev-parse --show-toplevel)/.git/COMMIT_EDITMSG'
abbr gg   'git lg'
abbr ggm  'git lg main..'
abbr glg  'git lg --all'
abbr gd   'git diff'
abbr gdc  'git diff --cached'
abbr gk   'git checkout'
abbr gb   'git branch'
abbr gbb  'git branch backup/(git branch --show-current)'
abbr gkb  'git checkout -b'
abbr gkbg 'git checkout -b goose/'
abbr gkm  'git checkout main'
abbr gdm  'git diff main'
abbr gsh  'git stash push -m '
abbr gsp  'git stash pop'
abbr gpub 'git push -u origin (git branch --show-current)'
abbr gcs  'git rev-parse --short HEAD | tr -d \' \\n\' | pbcopy'
abbr gcp  'git cherry-pick'
abbr gr   'git rebase'
abbr grm  'git rebase main'
abbr grc  'git rebase --continue'
abbr gci  'git clean -i'

# Graphite

abbr gtsu 'gt submit --stack --update-only'
abbr gtg  'gt get'

# Github
abbr pr   'gh pr'
abbr mypr 'gh pr list -a @me'
abbr prv  'gh pr view'
abbr prvw 'gh pr view --web'
abbr prk  'gh pr checkout'
abbr prs  'gh pr status'

# 1Password
alias ynab-token 'op item get "YNAB Personal Access Token" --fields password --reveal'

alias currentBranch "git branch | rg '\\*' | cut -d ' ' -f 2"

#Other Tools
alias lipsum 'cat $HOME/dotfiles/resources/lipsum.txt'
alias keyboardmaestro '/Applications/Keyboard\ Maestro.app/Contents/MacOS/keyboardmaestro'
alias km keyboardmaestro

#################################
#	COLORS
#################################

set fish_color_normal white
set fish_color_command white
set fish_color_param cyan
set fish_color_quote yellow
set fish_color_redirection blue
set fish_color_end cyan
set fish_color_error red
set fish_color_comment magenta
set fish_color_match green
set fish_color_search_match green
set fish_color_operator green
set fish_color_escape yellow
set fish_color_autosuggestion A0A0A0
set fish_color_cancel white

# Terminals on lucario get a dark blue background, badwolf's tardis blue mixed
# into its blackestgravel, so a tab on lucario stands out from one on another
# Mac. OSC 11 sets the terminal's background, and OSC 111 puts the theme's back
# when the shell exits, so an ssh session to lucario doesn't leave the tint.
if status is-interactive; and test (prompt_hostname) = lucario
	printf '\e]11;#122936\a'
	function __reset_lucario_background --on-event fish_exit
		printf '\e]111\a'
	end
end

#################################
#	FUNCTIONS
#################################

set fish_function_path ~/.config/fish/functions/*/ $fish_function_path

set fish_color_search_match --background=8A8A8A

function vimf --description 'Fuzzy file opener for vim'
	if fzf > $TMPDIR/fzf.result
		vim (cat $TMPDIR/fzf.result)
	end
end

function temp
    set -l UUID (uuidgen)
    set -l FILE /tmp/$UUID.$argv[1]
    nvim $FILE
    echo "Temp file located at $FILE"
end

function capitalize --description 'Capitalize the first letter of each word provided'
    awk '{for (i=1; i<=NF; ++i) { $i=toupper(substr($i,1,1)) tolower(substr($i,2)); } print }'
end

function fish_title
	if set -q WINDOW_TITLE
		echo $WINDOW_TITLE
		return
	end
	set -q argv[1]; or set argv fish
	if test $PWD = $HOME
		echo $argv
	else
		echo (prompt_pwd) : $argv;
	end
end

function title
	set -g WINDOW_TITLE "$argv"
end

function clear
    # preserve scrollback; do not send CSI 3J
	printf '\033[H\033[22J'
end

#################################
#	ENVIRONMENT VARIABLES
#################################

## GOPATH
set -gx GOPATH $HOME/go

## Perl local::lib (static equivalent of `perl -Mlocal::lib`, kept static for fast startup)
## CPAN modules install to ~/perl5 instead of Homebrew's Cellar, so they survive `brew upgrade perl`
set -gx PERL_LOCAL_LIB_ROOT $HOME/perl5
set -gx PERL5LIB $HOME/perl5/lib/perl5
set -gx PERL_MB_OPT "--install_base \"$HOME/perl5\""
set -gx PERL_MM_OPT "INSTALL_BASE=$HOME/perl5"

fish_add_path /opt/homebrew/bin #.................... Homebrew
fish_add_path $HOME/dotfiles/scripts/bin #........... Scripts
fish_add_path $GOPATH/bin #.......................... GOPATH
fish_add_path $HOME/perl5/bin #...................... Perl (local::lib)
fish_add_path $HOME/.local/bin #..................... Misc. local installs (e.g. Claude and mise install themselves here)
fish_add_path -a $HOME/.docker/bin #................. Docker Desktop CLI (appended, lowest priority)

## Work Specific Stuff
set WORK_SPECIFIC_DIR $HOME/dotfiles/work_specific
if [ -f $WORK_SPECIFIC_DIR/config.fish ] # Only do this one if the directory exists (i.e. only on a work computer)
    source $WORK_SPECIFIC_DIR/config.fish
end

## mise
## Puts the tools from mise/config.toml, or a project's mise.toml, ahead of everything above on PATH.
## Rust's cargo-installed binaries in ~/.cargo/bin come with it.
if command -q mise
    mise activate fish | source
end

## Starship

starship init fish | source
