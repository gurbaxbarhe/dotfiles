-- Default app for text and code files: hands each opened file to iterm-nvim, which opens it in nvim in an iTerm tab
on open droppedFiles
	repeat with droppedFile in droppedFiles
		set filePath to POSIX path of droppedFile
		set folderPath to do shell script "dirname " & quoted form of filePath
		do shell script "$HOME/.local/bin/iterm-nvim " & quoted form of filePath & " '' " & quoted form of folderPath
	end repeat
end open

on run
	display dialog "Set this app as the default for a file type, then open files with it." buttons {"OK"} default button "OK"
end run
