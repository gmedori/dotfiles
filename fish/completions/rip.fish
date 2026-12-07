# A function which filters options which starts with "-" from $argv.
function _swift_rip_preprocessor
    set -l results
    for i in (seq (count $argv))
        switch (echo $argv[$i] | string sub -l 1)
            case '-'
            case '*'
                echo $argv[$i]
        end
    end
end

function _swift_rip_using_command
    set -l currentCommands (_swift_rip_preprocessor (commandline -opc))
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

complete -c rip -n '_swift_rip_using_command "rip info"' -s h -l help -d 'Show help information.'
complete -c rip -n '_swift_rip_using_command "rip movie"' -l title -d 'The number `rip info` shows for the title to rip as the feature. Defaults to the longest title.'
complete -c rip -n '_swift_rip_using_command "rip movie"' -l extra -d 'A title to rip as an extra, with the extra\'s kind and the name Jellyfin shows. An extra without a name is named for the title\'s number. Kinds: behindthescenes, deleted, featurette, interview, scene, short, trailer, clip, extra.'
complete -c rip -n '_swift_rip_using_command "rip movie"' -l library -d 'The library\'s folder, which holds Movies and Inbox'
complete -c rip -n '_swift_rip_using_command "rip movie"' -s h -l help -d 'Show help information.'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l season -d 'The season\'s number'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l season-name -d 'The name a new season folder gets after the season\'s number, like "Johto League Champions"'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l episode -d 'The number of the disc\'s first episode'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l episodes -d 'The number of episodes on the disc, like the count printed on the case. rip stops before ripping when the disc would make a different number of episodes.'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l titles -d 'The numbers `rip info` shows for the titles to rip as episodes, in order. Defaults to every title.'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l split-title -d 'The number `rip info` shows for the title to split into episodes. Defaults to the longest title.'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l split-first -d 'The chapter the first episode starts at, counted from 1'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l split-step -d 'The number of chapters in each episode'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l split-count -d 'The number of episodes to split the title into'
complete -c rip -n '_swift_rip_using_command "rip tv"' -l library -d 'The library\'s folder, which holds TV Shows and Inbox'
complete -c rip -n '_swift_rip_using_command "rip tv"' -s h -l help -d 'Show help information.'
complete -c rip -n '_swift_rip_using_command "rip eject"' -s h -l help -d 'Show help information.'
complete -c rip -n '_swift_rip_using_command "rip" "info movie tv eject help"' -s h -l help -d 'Show help information.'
complete -c rip -n '_swift_rip_using_command "rip" "info movie tv eject help"' -f -a 'info' -d 'Lists the titles on the disc in the drive.'
complete -c rip -n '_swift_rip_using_command "rip" "info movie tv eject help"' -f -a 'movie' -d 'Rips a movie into the library.'
complete -c rip -n '_swift_rip_using_command "rip" "info movie tv eject help"' -f -a 'tv' -d 'Rips a TV disc\'s episodes into the library.'
complete -c rip -n '_swift_rip_using_command "rip" "info movie tv eject help"' -f -a 'eject' -d 'Ejects the disc in the drive.'
complete -c rip -n '_swift_rip_using_command "rip" "info movie tv eject help"' -f -a 'help' -d 'Show subcommand help information.'
