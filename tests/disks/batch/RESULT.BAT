FIND -C zebra /BATCH/WORDS.TXT
IF RESULT 1 ECHO zebra not found
FIND -C apple /BATCH/WORDS.TXT
IF RESULT 0 ECHO apple found
IF NOT RESULT 0 ECHO wrong
EXIT 7
ECHO not reached
