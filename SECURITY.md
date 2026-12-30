# Report a security problem

If a file or tool could expose private data, damage files or run unwanted code, report it privately.
Open **Security** on the [project page](https://github.com/Paul-HenriBJT/paname) and choose **Report a vulnerability**.
Give the version, the tool or game action, what happened and safe steps to repeat it.
Leave out passwords, private files and personal details. Keep the details out of public issues and pull requests while we check.

## Files the game uses

[The data script](tools/get-data.sh) checks the size and SHA-256 of the plan, scan pack, sound pack and two credit files
against [the manifest](tools/data.txt). The build also uses the movement pack in the project.
It replaces earlier builds at the output path. Use scripts, data and replacement packs from sources you trust.

The game reads local saves. After an unexpected stop, **Show report** reveals `Paname-report.txt` beside the save.
It contains version and Mac details, the last loading step and up to 200 game log lines.
Nothing is sent automatically. Read the file and remove private details before sharing it.

For an ordinary game fault, choose **Report a fault** in [New issue](https://github.com/Paul-HenriBJT/paname/issues/new/choose).
Those reports are public.
