; ===========================================================================
; SP-DOS - programs\install\text.asm
; What INSTALL says.
; ===========================================================================

w_undo          db      '-UNDO', 0
w_yes           db      'YES', 0
w_install       db      'INSTALL', 0
w_update        db      'UPDATE', 0
w_undoit        db      'UNDO', 0

t_eol           db      10, 0
t_usage         db      'INSTALL             put SP-DOS on this computer''s hard drive', 10
                db      'INSTALL -?          this text', 10
                db      'INSTALL -UNDO file  put back the partition table in a file INSTALL saved,', 10
                db      '                    for example INSTALL -UNDO */OLDTABLE.1', 10, 0
t_noperson      db      'INSTALL asks questions, so its input can''t come from a file or a pipe.', 10, 0

t_intro         db      10
                db      'INSTALL puts SP-DOS on this computer''s hard drive.', 10, 10
                db      'You don''t need it to use SP-DOS. SP-DOS runs from a USB stick, and then the', 10
                db      'hard drive stays as it is. INSTALL is for a computer that should have SP-DOS', 10
                db      'on it for good.', 10, 10
                db      'The hard drive is where Windows is, and all the files on this computer. If', 10
                db      'something goes wrong, or the wrong thing is chosen, they can be lost. So:', 10, 10
                db      '  - Make a backup first, on another disk, and check that you can read it.', 10
                db      '  - If this is not your own computer, ask its owner.', 10
                db      '  - If Windows uses BitLocker, have its recovery key at hand.', 10
                db      '  - Plug a laptop in.', 10, 10
                db      'INSTALL asks twice before it changes the hard drive. Until you have typed', 10
                db      'both answers, nothing is written. Pressing Enter alone stops it.', 10, 10, 0
t_look          db      'Type YES to look at the hard drives (that changes nothing), or press Enter', 10
                db      'to stop: ', 0
t_unchanged     db      'Stopped. Nothing on the hard drive was changed.', 10, 0

; --- The drives ---
t_looking       db      'Looking...', 10, 0
t_drives        db      10, 'Hard drives in this computer:', 10, 0
t_drive         db      10, '  Drive ', 0
t_colon         db      ': ', 0
t_mb            db      ' MB', 0
t_comma         db      ', ', 0
t_indent        db      '      ', 0
t_two           db      '  ', 0
t_freepiece     db      '      Free, in one piece: ', 0
t_haswin        db      '      Windows is on this drive.', 10, 0
t_haslinux      db      '      Linux is on this drive.', 10, 0
t_nofree        db      '      There''s no free space for SP-DOS.', 10, 0
t_isempty       db      '      Empty: there''s nothing on it.', 10, 0
t_ismbr         db      '      Has an older kind of partition table (MBR). SP-DOS can''t be added', 10
                db      '      to it, only take the whole drive.', 10, 0
t_isvolume      db      '      Has something on it, but no partition table.', 10, 0
t_isbad         db      '      Its partition table is damaged, or is a kind INSTALL doesn''t know.', 10
                db      '      INSTALL leaves this drive alone.', 10, 0
t_nodrives      db      10, 'No hard drive was found that INSTALL can use. It can''t use the disk SP-DOS', 10
                db      'started from, USB and other removable disks, or a disk with blocks that', 10
                db      'aren''t 512 bytes.', 10, 0
t_which         db      10, 'Which drive is SP-DOS for? Type its number, or press Enter to stop: ', 0
t_nosuch        db      'There''s no such number in the list.', 10, 0

k_system        db      'EFI system partition', 0
k_reserved      db      'Reserved by Windows', 0
k_windows       db      'Windows, or data', 0
k_recovery      db      'Windows recovery', 0
k_linux         db      'Linux', 0
k_swap          db      'Linux swap', 0
k_mac           db      'macOS', 0
k_spdos         db      'SP-DOS', 0
k_spdata        db      'Data, made by SP-DOS', 0
k_other         db      'Something else', 0

; --- Free space, or the whole drive ---
t_hasroom       db      10, 'This drive has ', 0
t_hasroom2      db      ' MB free. There are two ways:', 10, 10
                db      '  1  Use the free space. Everything that''s on the drive stays.', 10
                db      '  2  Use the whole drive. EVERYTHING ON IT IS ERASED.', 10, 10
                db      'Type 1 or 2, or press Enter to stop: ', 0
t_noroom        db      10, 'This drive has no free space of 100 MB or more.', 10, 10
                db      'If Windows is on it, Windows can make room: start Windows, right-click the', 10
                db      'Start button, choose Disk Management, right-click the C: drive and choose', 10
                db      'Shrink Volume. Leave the new space "Unallocated", and run INSTALL again.', 10
                db      'INSTALL can''t do that itself.', 10, 10
                db      'INSTALL can also use the whole drive. Then EVERYTHING ON IT IS ERASED.', 10, 10, 0
t_onlywhole     db      10, 'SP-DOS can only be put on this drive by using all of it. EVERYTHING ON IT IS', 10
                db      'ERASED then.', 10, 10, 0
t_emptyone      db      10, 'This drive is empty, so SP-DOS can have all of it.', 10, 0
t_wholeask      db      'Type 2 to use the whole drive, or press Enter to stop: ', 0
t_noslots       db      'The drive''s partition table is full.', 10, 0

; --- Sizes ---
t_why           db      10, 'SP-DOS gets a partition of its own. The rest can be one or more partitions for', 10
                db      'your files, called /DATA1, /DATA2 and so on. It''s best to keep the two apart:', 10
                db      'SP-DOS can be put on again, or replaced by a newer one, and your files aren''t', 10
                db      'touched. SP-DOS''s own partition can be small, and SP-DOS doesn''t write to it', 10
                db      'unless you say so. Type sizes like 500 MB, 20 GB or 1 TB.', 10, 0
t_syssize       db      10, 'How big should SP-DOS''s own partition be? From 100 MB to ', 0
t_enter500      db      '.', 10, 'Enter means ', 0
t_prompt        db      ': ', 0
t_howmany       db      10, 'How many partitions for your files? 0 to 9, and Enter means 1: ', 0
t_nodata        db      10, 'Without one, your files go on SP-DOS''s own partition, and SP-DOS will be able', 10
                db      'to write to all of it.', 10, 0
t_datasize      db      10, 'How big should /', 0
t_datasize2     db      ' be? From 100 MB to ', 0
t_badsize       db      'That isn''t a size from 100 MB to ', 0
t_badcount      db      'Type a number from 0 to 9.', 10, 0
t_nomore        db      10, 'There''s no room for more partitions.', 10, 0
t_dot           db      '.', 10, 0

; --- The plan ---
t_plan          db      10, 'This is the plan for drive ', 0
t_open          db      ' (', 0
t_close         db      '):', 10, 10, 0
t_stays         db      '  Stays  ', 0
t_new           db      '  New    ', 0
t_forsystem     db      'SP-DOS itself', 0
t_fordata       db      'your files', 0
t_willerase     db      10, 'EVERYTHING THAT IS ON THIS DRIVE NOW IS ERASED: every program, every picture', 10
                db      'and every document, and Windows too if it''s there. It can''t be brought back.', 10, 0
t_willstay      db      10, 'What''s on the drive now stays as it is.', 10, 0
t_first         db      10, 'Is that what you want? Type YES to go on, or press Enter to stop: ', 0
t_last          db      10, 'Last question. Nothing has been written yet. After this, the hard drive is', 10
                db      'changed. Have you made a backup, and is the plan right?', 10, 10, 0
t_lastadd       db      'Type INSTALL to do it now, or press Enter to stop: ', 0
t_lasterase     db      'To erase the whole drive, type ERASE and its size in MB, like this:', 10, 10, '    ', 0
t_lasterase2    db      10, 10, 'or press Enter to stop: ', 0
w_erase         db      'ERASE ', 0

; --- Doing it ---
t_saved         db      10, 'The partition table the drive has now is in the file ', 0
t_cantsave      db      'The drive''s partition table can''t be saved on the disk SP-DOS started from, so', 10
                db      'INSTALL doesn''t go on. Is it full, or write-protected?', 10, 0
t_changed       db      'The drive''s partition table isn''t what it was a moment ago.', 10, 0
t_table         db      'Writing the new partition table... ', 0
t_ok            db      'done.', 10, 0
t_putback       db      'That didn''t work, and the old partition table was put back.', 10, 0
t_worse         db      'That didn''t work, and the old partition table couldn''t be put back either.', 10
                db      'Don''t change anything on the drive. The old table is in the file ', 0
t_making        db      'Making /', 0
t_dots          db      '... ', 0
t_mapname       db      'INSTALL: making /', 0
t_copying       db      'Copying SP-DOS... ', 0
t_maptitle      db      'INSTALL: copying SP-DOS', 0
t_files         db      ' files, and they were read back and compared.', 10, 0
t_differs       db      'A file that was copied isn''t the same as the original: ', 0
t_cantcopy      db      'SP-DOS couldn''t be copied. The new partitions are there, but SP-DOS won''t start', 10
                db      'from them. Put the old partition table back with INSTALL -UNDO and the name of', 10
                db      'the file it''s in, shown above. Then run INSTALL again.', 10, 0
t_nosource      db      'SP-DOS''s own files can''t be found on the disk it started from.', 10, 0
t_nofit        db      'SP-DOS''s files don''t fit in a partition of that size. They need ', 0

; --- Starting it ---
t_order         db      10, 'When the PC is switched on, it starts what comes first on its own list. What''s', 10
                db      'first now stays first, unless you say otherwise, and you choose SP-DOS in the', 10
                db      'boot menu. Type FIRST if SP-DOS should start by itself, or press Enter for no: ', 0
w_first         db      'FIRST', 0
t_inlist        db      'SP-DOS is on the PC''s list of things to start, at the end.', 10, 0
t_infirst       db      'SP-DOS is first on the PC''s list of things to start.', 10, 0
t_notinlist     db      'This PC''s firmware didn''t let INSTALL put SP-DOS on its list of things to start.', 10
                db      'Look in its boot menu for the hard drive, or add an entry in its setup screens', 10
                db      'for the file \EFI\BOOT\BOOTX64.EFI on SP-DOS''s partition.', 10, 0
t_end           db      10, 'SP-DOS is on the hard drive. Type RESTART and take the USB stick out. If', 10
                db      'something else starts, press the key for the PC''s boot menu and choose SP-DOS', 10
                db      'there. Keep the stick: it can start the PC if something goes wrong, and it has', 10
                db      'the old partition table on it.', 10, 0
t_updated       db      10, 'SP-DOS on the hard drive is this version now. Nothing else was changed.', 10, 0

t_hassystem     db      10, 'SP-DOS is on this computer already, in /', 0
t_hassystem2    db      '. INSTALL can put the SP-DOS', 10
                db      'you''re running now there. Your files, the other partitions and STARTUP.BAT stay', 10
                db      'as they are. (If INSTALL was cut short there, by a power cut for example, it''s', 10
                db      'better to put the old partition table back first: see INSTALL -?)', 10, 10
                db      'Type UPDATE to do that, or press Enter to see the hard drives instead: ', 0
t_sure          db      10, 'SP-DOS''s files in /', 0
t_sure2         db      ' will be replaced. Type YES to do it now, or press', 10, 'Enter to stop: ', 0

; --- -UNDO ---
t_notsaved      db      'That isn''t a file with a partition table that INSTALL saved.', 10, 0
t_undo1         db      10, 'INSTALL -UNDO puts back the partition table this drive had before INSTALL:', 10, 10, '    ', 0
t_undo2         db      10, 10, 'The partitions INSTALL made disappear, with all the files on them. If INSTALL', 10
                db      'used free space, everything else is as it was. If it used the whole drive, the', 10
                db      'old partitions are there again, but some of what was in them has been written', 10
                db      'over.', 10, 10, 0
t_undofirst     db      'Is that what you want? Type YES to go on, or press Enter to stop: ', 0
t_undolast      db      'Last question. Type UNDO to do it now, or press Enter to stop: ', 0
t_nodisk        db      'The drive that table belongs to isn''t there, or its table has been changed since.', 10, 0
t_undone        db      'The old partition table is back. Type RESTART before you do anything else.', 10, 0
t_stick         db      'Start SP-DOS from the USB stick for this, not from the hard drive.', 10, 0

n_startup       db      'STARTUP.BAT', 0
t_bat1          db      '@REM Made by INSTALL. SP-DOS runs this file when it starts.', 13, 10, 0
t_bat2          db      'SET TEMP=/', 0
t_bat3          db      13, 10, 'PREFIX /', 0
t_bat4          db      'GUARD SYSTEM OFF', 0
t_crlf          db      13, 10, 0
