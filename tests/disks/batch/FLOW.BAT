REM IF, GOTO and labels
IF "%1"=="" GOTO NOARG
ECHO The parameter is %1
GOTO END
:NOARG
ECHO No parameter given
:END
IF EXIST /BATCH/ARGS.BAT ECHO ARGS.BAT is there
IF NOT EXIST /BATCH/NOSUCH.TXT ECHO NOSUCH.TXT is not
IF %1==red ECHO The colour is red
ECHO Last line of FLOW
