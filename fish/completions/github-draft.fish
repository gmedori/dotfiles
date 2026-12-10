# A function which filters options which starts with "-" from $argv.
function _swift_github-draft_preprocessor
    set -l results
    for i in (seq (count $argv))
        switch (echo $argv[$i] | string sub -l 1)
            case '-'
            case '*'
                echo $argv[$i]
        end
    end
end

function _swift_github-draft_using_command
    set -l currentCommands (_swift_github-draft_preprocessor (commandline -opc))
    set -l expectedCommands (string split " " $argv[1])
    set -l subcommands (string split " " $argv[2])
    if [ (count $currentCommands) -ge (count $expectedCommands) ]
        for i in (seq (count $expectedCommands))
            if [ $currentCommands[$i] != $expectedCommands[$i] ]
                return 1
            end
        end
        if [ (count $currentCommands) -eq (count $expectedCommands) ]
            return 0
        end
        if [ (count $subcommands) -gt 1 ]
            for i in (seq (count $subcommands))
                if [ $currentCommands[(math (count $expectedCommands) + 1)] = $subcommands[$i] ]
                    return 1
                end
            end
        end
        return 0
    end
    return 1
end

complete -c github-draft -n '_swift_github-draft_using_command "github-draft prepare"' -l alt -d 'Alt text for attachment N, used over any the draft gives it. Repeat it for more attachments.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft prepare"' -s h -l help -d 'Show help information.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft create"' -l draft -d 'Open the pull request as a draft.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft create"' -l label -d 'Add this label to the pull request. Repeat it for more labels.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft create"' -s h -l help -d 'Show help information.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft update"' -s h -l help -d 'Show help information.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft" "prepare create update help"' -s h -l help -d 'Show help information.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft" "prepare create update help"' -f -a 'prepare' -d 'Stages drafts and their images and videos, and prints what it found as JSON.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft" "prepare create update help"' -f -a 'create' -d 'Opens the pull request or files the issues that `prepare` staged.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft" "prepare create update help"' -f -a 'update' -d 'Updates the filed issues that `prepare` staged, from their drafts\' titles and bodies.'
complete -c github-draft -n '_swift_github-draft_using_command "github-draft" "prepare create update help"' -f -a 'help' -d 'Show subcommand help information.'
