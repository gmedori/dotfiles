# A function which filters options which starts with "-" from $argv.
function _swift_table_preprocessor
    set -l results
    for i in (seq (count $argv))
        switch (echo $argv[$i] | string sub -l 1)
            case '-'
            case '*'
                echo $argv[$i]
        end
    end
end

function _swift_table_using_command
    set -l currentCommands (_swift_table_preprocessor (commandline -opc))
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

complete -c table -n '_swift_table_using_command "table"' -l align -d 'How each column lines up, as a comma-separated list of `left` and `right`. Columns past the end of the list line up on the left.'
complete -c table -n '_swift_table_using_command "table"' -l header -d 'Draw a rule under the first row, which holds the column names'
complete -c table -n '_swift_table_using_command "table"' -l style -d 'The characters to draw the table with' -r -f -k -a 'square rounded heavy double mixed minimal markdown'
complete -c table -n '_swift_table_using_command "table"' -l skill -d 'Print instructions for coding agents on drawing tables with `table`, then exit'
complete -c table -n '_swift_table_using_command "table"' -s h -l help -d 'Show help information.'
