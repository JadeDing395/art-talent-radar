on run
	set launcherPath to "/Users/jade/Desktop/DD/TalentCompass/scripts/launch-scouter.sh"
	try
		do shell script quoted form of launcherPath
	on error errorMessage number errorNumber
		display dialog errorMessage buttons {"好的"} default button "好的" with icon stop
	end try
end run
