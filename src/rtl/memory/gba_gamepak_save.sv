// Import a byte-wide save into the normal save SRAM, then sync on request.
// The caller locks guest writes and owns the raw SRAM port during writeback.
// The pre-write image is fetched from the cart for SD backup.
//
// LARGE_SAVE: ADDRESS_BITS covers 128 KiB Flash; large_save selects the full
// range, otherwise Flash uses half and a linear (SRAM) save a quarter. The
// Flash engine below switches banks; the chip ID must match the capacity.
//
// Reproduction boards (BF5B, BF4B, BF6D) hold 128 KiB but switch banks through
// the ROM bus, so a 128 KiB import identifies the chip before it reads. The
// method found there (rom_bank) holds until the next import, and a commit
// whose ID asks for the other one is refused: its import and backup would have
// read one bank twice. Some of these chips have only 64 KiB, which then answers
// for both banks. CONFIRM compares the banks, and such a chip is never written.
//
// FALLBACK_SAVE: when a commit is refused or fails after its pre-write backup
// (unsupported chip, I/O or verify error), the working save is written to SD
// through the same backup writer (backup_fallback names it CODE-unsaved.sav),
// because Play Cartridge has no SD save slot of its own.
//
// EEPROM_MEDIA: with eeprom set, the engine port drives gba_gamepak_eeprom,
// which presents the chip as bytes in 8-byte sectors (one 64-bit block).
// Import first measures the capacity (IDENTIFY: 512 B or 8 KiB), reads the
// chip, then re-reads it and compares with the stored copy (CONFIRM). A
// difference, or a chip that read as all 0xFF, leaves the import usable but
// untrusted, and an untrusted chip is never written. Commits also need the
// game's address width to match the chip's (write_permitted), skip the Flash
// ID check, program every byte of a changed block (no 0xFF skip; there is no
// erase), and stop for the session after an I/O or verify error. A refused
// commit goes straight to the fallback file without touching the cartridge.
//
// PRESERVE (with REUSE_BACKUP): once the import is good and preserve_allowed
// holds, the pre-write backup is taken in the background, without the guest
// write lock, and its CODE-bk.idx advance is deferred (backup_defer). The
// first game write afterwards makes that advance (backup_index_only) while
// the game is still saving, so the commit that follows needs no APF command:
// the Pocket does not answer one while it waits to reset. A commit that
// still finds the advance owed makes it first.
// Dropping preserve_allowed abandons it; it is retried when allowed again,
// and a commit without a verified backup takes one as before.
module gba_gamepak_save #(
    parameter integer ADDRESS_BITS=16,
    parameter integer SECTOR_BITS=12,
    parameter bit LINEAR_SAVE=0,
    parameter bit REUSE_BACKUP=0,
    parameter bit LARGE_SAVE=0,
    parameter integer BACKUP_CHUNK_BYTES=256,
    parameter bit FALLBACK_SAVE=0,
    parameter bit EEPROM_MEDIA=0,
    parameter bit PRESERVE=0
)(
    input wire clk,enable,import_start,commit_start,locked,
    input wire linear_save,
    input wire large_save,
    // EEPROM_MEDIA only; tie off otherwise.
    input wire eeprom,eeprom_narrow,write_permitted,
    output wire writeback_allowed,
    // PRESERVE only; tie preserve_allowed and guest_write low otherwise.
    input wire preserve_allowed,guest_write,
    output wire backup_defer,backup_index_only,
    input wire backup_ready,backup_error,
    input wire backup_fill,
    input wire [ADDRESS_BITS-1:0] backup_offset,
    output wire backup_filled,backup_chunk_error,
    output wire backup_request,write_lock,reset_block,
    output wire backup_fallback,
    output reg busy=0,
    output reg import_done=0,
    output reg import_ok=0,
    output reg [2:0] result=0,
    output wire flash_request,
    output reg rom_bank=0,
    output reg [1:0] flash_operation,
    output wire [ADDRESS_BITS-1:0] flash_address,
    output wire [7:0] flash_wdata,
    input wire flash_ready,flash_done,flash_error,
    input wire [7:0] flash_rdata,
    input wire [15:0] flash_id,
    output wire raw_read,raw_write,
    output wire [ADDRESS_BITS-3:0] raw_address,
    output wire [31:0] raw_wdata,
    input wire raw_idle,raw_done,raw_error,
    input wire [31:0] raw_rdata,
    input wire backup_read,
    input wire [ADDRESS_BITS-3:0] backup_word,
    output reg [31:0] backup_rdata
);
    localparam READ=0, IDENTIFY=1, PROGRAM=2, ERASE=3;
    localparam IDLE=0, LOCK=1, REQUEST=2, FLASH_WAIT=3, SRAM_WRITE=4,
               SRAM_READ=5, SRAM_WAIT=6, COMPARE=7, BACKUP=8, PROGRAM_BYTE=9,
               BACKUP_CHUNK=10, BACKUP_IO_ERROR=11, FALLBACK_STORE=12, FALLBACK_WAIT=13;
    localparam IMPORT=0, SNAPSHOT=1, SCAN=2, REWRITE=3, VERIFY=4, CHECK_ID=5, FALLBACK=6, CONFIRM=7;
    localparam [2:0] SUCCESS=1, UNSUPPORTED=2, IO_ERROR=3, VERIFY_ERROR=4, BACKUP_ERROR=5;
    wire eeprom_mode=EEPROM_MEDIA && eeprom;
    wire linear=LINEAR_SAVE && linear_save && !eeprom_mode;
    reg [3:0] phase=IDLE;
    reg [2:0] pass;
    reg [ADDRESS_BITS-1:0] cursor;
    reg [31:0] word_data;
    reg changed;
    reg backup_verified=0;
    // preserving: background backup running; index_owed: its deferred index
    // advance is still to be made; indexing: a commit is making it now.
    reg preserving=0,preserve_done=0,index_owed=0,indexing=0;
    // index_alone: the advance runs on its own, asked for by a game write.
    reg index_alone=0,index_wanted=0;
    reg [2:0] fallback_code=0;
    // EEPROM import trust: a matching confirmation read with some 0 data bit.
    // With rom_bank: the banks differ, or the chip is blank.
    reg trusted=0,write_failed=0,data_zero=0;
    assign writeback_allowed=EEPROM_MEDIA && import_ok && trusted && !write_failed;
    wire in_fallback=FALLBACK_SAVE && pass==FALLBACK;
    wire [7:0] desired=word_data[7:0];
    // An EEPROM sector is one 8-byte block; Flash sectors are 4 KiB, or the
    // 128-byte page an Atmel chip erases and writes in one step.
    wire paged=!eeprom_mode && !linear && !(LARGE_SAVE && large_save) && flash_id==16'h3d1f;
    wire repro_id=LARGE_SAVE && (flash_id==16'h5bbf || flash_id==16'h4bbf || flash_id==16'h6dbf);
    wire [ADDRESS_BITS-1:0] sector_mask=eeprom_mode ? ADDRESS_BITS'(7) : paged ? ADDRESS_BITS'(127) :
        rom_bank ? (flash_id==16'h6dbf ? ADDRESS_BITS'(32767) : ADDRESS_BITS'(2047)) :
        ADDRESS_BITS'({SECTOR_BITS{1'b1}});
    wire [ADDRESS_BITS-1:0] sector_base=cursor & ~sector_mask;
    wire sector_last=(cursor & sector_mask)==sector_mask;
    // Capacity is the full range shifted down by 0, 1 or 2 address bits.
    wire large_mode=LARGE_SAVE && large_save;
    wire [1:0] shrink=LARGE_SAVE ? (large_mode ? 2'd0 : linear ? 2'd2 : 2'd1) : {1'b0,linear};
    wire [ADDRESS_BITS-1:0] last_address=!eeprom_mode ? ({ADDRESS_BITS{1'b1}} >> shrink) :
        eeprom_narrow ? ADDRESS_BITS'(511) : ADDRESS_BITS'(8191);
    wire last_byte=cursor==last_address;
    wire last_sector=(cursor | sector_mask)==last_address;
    // 64 KiB: Macronix MX29L512, SST 39VF512, Panasonic MN63F805, Atmel AT29LV512.
    // 128 KiB: Macronix MX29L010, Sanyo LE26FV10N1TS (banked).
    // Reproduction 128 KiB: labelled SST49LF080A, SST25VF064C and SST39VF6401B.
    wire identify_ok=rom_bank ? repro_id && trusted : large_mode ? (flash_id==16'h09c2 || flash_id==16'h1362) :
        (flash_id==16'h1cc2 || flash_id==16'hd4bf || flash_id==16'h3d1f || (LARGE_SAVE && flash_id==16'h1b32));
    wire [31:0] imported_word={flash_rdata,word_data[31:8]};
    localparam integer CHUNK_BITS=$clog2(BACKUP_CHUNK_BYTES);
    (* ramstyle="M10K, no_rw_check" *) reg [31:0] archive_chunk[0:BACKUP_CHUNK_BYTES/4-1];
    always @(posedge clk)begin
        if(backup_read)backup_rdata<=archive_chunk[backup_word[CHUNK_BITS-3:0]];
        if(phase==FLASH_WAIT && flash_done && pass==SNAPSHOT && flash_operation==READ &&
            cursor[1:0]==3)archive_chunk[cursor[CHUNK_BITS-1:2]]<=imported_word;
        else if(FALLBACK_SAVE && phase==FALLBACK_STORE)archive_chunk[cursor[CHUNK_BITS-1:2]]<=word_data;
    end
    // The fallback first drops its request until the writer has left the
    // pre-write run's ready/error state, so that result is never reused.
    assign backup_request=busy && (pass==SNAPSHOT || in_fallback) && phase!=LOCK && phase!=FALLBACK_WAIT;
    assign backup_fallback=in_fallback;
    assign backup_filled=phase==BACKUP_CHUNK;
    assign backup_chunk_error=phase==BACKUP_IO_ERROR;
    assign backup_defer=PRESERVE && preserving;
    assign backup_index_only=PRESERVE && indexing;
    // The background backup reads only the cartridge, so the guest keeps
    // writing; a reset waits only until it is abandoned.
    assign write_lock=busy && pass!=IMPORT && pass!=CONFIRM && !backup_defer && !index_alone;
    assign reset_block=busy && (pass==CHECK_ID || pass==SCAN || pass==REWRITE || pass==VERIFY || in_fallback ||
        backup_defer);
    assign flash_request=enable && phase==REQUEST;
    // The bank comparison reads the upper bank against the stored lower one.
    assign flash_address=cursor ^ {rom_bank && pass==CONFIRM,{(ADDRESS_BITS-1){1'b0}}};
    assign flash_wdata=desired;
    assign raw_read=enable && phase==SRAM_READ && raw_idle;
    assign raw_write=enable && phase==SRAM_WRITE && raw_idle;
    assign raw_address=cursor[ADDRESS_BITS-1:2];
    assign raw_wdata=word_data;

    task finish(input [2:0] code);
        begin
            result<=code;busy<=0;phase<=IDLE;
            if(pass==IMPORT || pass==CONFIRM)begin import_done<=1;import_ok<=code==SUCCESS;end
            if(eeprom_mode && (code==IO_ERROR || code==VERIFY_ERROR))write_failed<=1;
        end
    endtask
    task import_end(input bit trust);
        begin result<=SUCCESS;busy<=0;phase<=IDLE;import_done<=1;import_ok<=1;trusted<=trust;end
    endtask
    // After a verified pre-write backup, a refused or failed commit saves the
    // working copy to SD instead of ending with the session unsaved.
    task fail(input [2:0] code);
        begin
            if(FALLBACK_SAVE && pass!=IMPORT && pass!=SNAPSHOT && pass!=FALLBACK && pass!=CONFIRM)begin
                fallback_code<=code;pass<=FALLBACK;phase<=FALLBACK_WAIT;
            end else finish(code);
        end
    endtask
    task access_flash(input [1:0] op);
        begin flash_operation<=op;phase<=REQUEST;end
    endtask
    task start_sector(input [2:0] mode,input [ADDRESS_BITS-1:0] base);
        begin
            pass<=mode;cursor<=base;
            changed<=0;phase<=SRAM_READ;
        end
    endtask
    task next_sector;
        begin
            if(last_sector)finish(SUCCESS);
            else start_sector(SCAN,cursor+1'b1);
        end
    endtask
    task preserve_end(input bit verified);
        begin
            busy<=0;phase<=IDLE;preserving<=0;preserve_done<=1;
            if(verified)begin backup_verified<=1;index_owed<=1;end
        end
    endtask
    task after_backup;
        begin
            if(linear || eeprom_mode)start_sector(SCAN,0);
            else begin pass<=CHECK_ID;access_flash(IDENTIFY);end
        end
    endtask
    task advance_byte;
        begin
            cursor<=cursor+1'b1;
            word_data<={8'd0,word_data[31:8]};
            if(cursor[1:0]==3)phase<=SRAM_READ;
            else if(pass==REWRITE)phase<=PROGRAM_BYTE;
            else access_flash(READ);
        end
    endtask

    always @(posedge clk)begin
        if(PRESERVE && guest_write && enable)index_wanted<=1;
        if(!enable)begin
            phase<=IDLE;busy<=0;import_done<=0;import_ok<=0;result<=0;backup_verified<=0;
            trusted<=0;write_failed<=0;data_zero<=0;rom_bank<=0;
            preserving<=0;preserve_done<=0;index_owed<=0;indexing<=0;index_alone<=0;index_wanted<=0;
        end
        else if(busy && pass!=SNAPSHOT && raw_error)fail(IO_ERROR);
        else if(PRESERVE && (preserving || index_alone) && !preserve_allowed &&
                (phase==BACKUP || phase==BACKUP_CHUNK || phase==BACKUP_IO_ERROR))begin
            // Abandoned between cartridge reads; the writer stops on its own.
            // An abandoned advance stays owed for the commit.
            busy<=0;phase<=IDLE;preserving<=0;indexing<=0;index_alone<=0;
        end
        else case(phase)
            IDLE:if(import_start || (commit_start && import_ok &&
                    (!eeprom_mode || (trusted && !write_failed && write_permitted))))begin
                result<=0;busy<=1;cursor<=0;
                if(import_start)begin
                    pass<=IMPORT;trusted<=0;data_zero<=0;rom_bank<=0;
                    // EEPROM capacity and the 128 KiB bank method come first.
                    access_flash(eeprom_mode || large_mode ? IDENTIFY : READ);
                end
                else begin pass<=SNAPSHOT;phase<=LOCK;end
            end else if(FALLBACK_SAVE && eeprom_mode && commit_start && import_done)begin
                // The cart may not be written: keep the session on SD.
                result<=0;busy<=1;fallback_code<=UNSUPPORTED;pass<=FALLBACK;phase<=LOCK;
            end else if(PRESERVE && index_owed && (index_wanted || guest_write) && preserve_allowed)begin
                busy<=1;pass<=SNAPSHOT;indexing<=1;index_alone<=1;phase<=BACKUP;
            end else if(PRESERVE && REUSE_BACKUP && import_ok && preserve_allowed && !preserve_done &&
                    !backup_verified && (!eeprom_mode || trusted))begin
                busy<=1;pass<=SNAPSHOT;preserving<=1;phase<=BACKUP;
            end
            LOCK:if(locked)begin
                if(in_fallback)phase<=BACKUP;
                else if(REUSE_BACKUP && backup_verified)begin
                    // First write after a background backup: advance the index.
                    if(PRESERVE && index_owed)begin indexing<=1;phase<=BACKUP;end
                    else after_backup();
                end else phase<=BACKUP;
            end
            REQUEST:if(flash_ready)phase<=FLASH_WAIT;
            FLASH_WAIT:if(flash_done)begin
                if(flash_error)begin
                    if(pass==SNAPSHOT)phase<=BACKUP_IO_ERROR;
                    else if(pass==IMPORT)finish(IO_ERROR);
                    else fail(IO_ERROR);
                end
                else case(flash_operation)
                    IDENTIFY:if(pass==IMPORT)begin rom_bank<=large_mode && !eeprom_mode && repro_id;access_flash(READ);end
                        else if(identify_ok)start_sector(SCAN,0);else fail(UNSUPPORTED);
                    ERASE:begin pass<=REWRITE;phase<=SRAM_READ;end
                    PROGRAM:if(sector_last)start_sector(VERIFY,sector_base);else advance_byte();
                    default:case(pass)
                        IMPORT,SNAPSHOT:begin
                            word_data<=imported_word;
                            if(pass==IMPORT && flash_rdata!=8'hff)data_zero<=1;
                            if(cursor[1:0]==3 && pass==IMPORT)phase<=SRAM_WRITE;
                            else if(pass==SNAPSHOT && (&cursor[CHUNK_BITS-1:0]))phase<=BACKUP_CHUNK;
                            else begin cursor<=cursor+1'b1;access_flash(READ);end
                        end
                        default:phase<=COMPARE;
                    endcase
                endcase
            end
            SRAM_WRITE:if(raw_write)phase<=SRAM_WAIT;
            SRAM_READ:if(raw_read)phase<=SRAM_WAIT;
            SRAM_WAIT:if(raw_done)begin
                if(pass==IMPORT)begin
                    // EEPROM imports are confirmed by a second full read.
                    if(last_byte)begin
                        if(eeprom_mode || rom_bank)start_sector(CONFIRM,0);else finish(SUCCESS);
                    end
                    else begin cursor<=cursor+1'b1;access_flash(READ);end
                end else begin
                    word_data<=raw_rdata;
                    if(in_fallback)phase<=FALLBACK_STORE;
                    else if(pass==REWRITE)phase<=PROGRAM_BYTE;
                    else access_flash(READ);
                end
            end
            COMPARE:if((EEPROM_MEDIA || LARGE_SAVE) && pass==CONFIRM)begin
                    // EEPROM: a second read that differs means unreliable
                    // contacts. Banks: a difference shows that both exist.
                    if(flash_rdata!=desired)import_end(rom_bank);
                    else if(rom_bank ? &cursor[ADDRESS_BITS-2:0] : last_byte)import_end(data_zero ^ rom_bank);
                    else advance_byte();
                end
                else if(pass==VERIFY && flash_rdata!=desired)fail(VERIFY_ERROR);
                else if(pass==SCAN && linear && flash_rdata!=desired)begin
                    changed<=1;access_flash(PROGRAM);
                end
                else if(!sector_last)begin
                    changed<=changed || flash_rdata!=desired;
                    advance_byte();
                end else if(pass==VERIFY || !(changed || flash_rdata!=desired))next_sector();
                else if(linear)start_sector(VERIFY,sector_base);
                else begin
                    cursor<=sector_base;
                    if(paged)begin pass<=REWRITE;phase<=SRAM_READ;end
                    else access_flash(ERASE);
                end
            // Erased Flash already holds 0xFF; EEPROM and Atmel write whole sectors.
            PROGRAM_BYTE:if(desired==8'hff && !eeprom_mode && !paged)begin
                if(sector_last)start_sector(VERIFY,sector_base);else advance_byte();
            end else access_flash(PROGRAM);
            BACKUP:if(PRESERVE && indexing)begin
                    // A failed index update still leaves the slot verified.
                    if(backup_ready || backup_error)begin
                        indexing<=0;index_owed<=0;index_wanted<=0;
                        if(index_alone)begin index_alone<=0;busy<=0;phase<=IDLE;end
                        else after_backup();
                    end
                end
                else if(backup_error)begin
                    if(PRESERVE && preserving)preserve_end(0);
                    else finish(in_fallback ? fallback_code : BACKUP_ERROR);
                end
                else if(backup_ready)begin
                    if(in_fallback)finish(fallback_code);
                    else if(PRESERVE && preserving)preserve_end(1);
                    else begin
                        backup_verified<=1;
                        after_backup();
                    end
                end
                else if(backup_fill)begin
                    cursor<=backup_offset;
                    if(in_fallback)phase<=SRAM_READ;else access_flash(READ);
                end
            FALLBACK_WAIT:if(!backup_ready && !backup_error)phase<=BACKUP;
            FALLBACK_STORE:if(&cursor[CHUNK_BITS-1:2])phase<=BACKUP_CHUNK;
                else begin cursor<=cursor+3'd4;phase<=SRAM_READ;end
            BACKUP_CHUNK:if(!backup_fill)phase<=BACKUP;
            BACKUP_IO_ERROR:if(backup_error)begin
                if(PRESERVE && preserving)preserve_end(0);else finish(IO_ERROR);
            end
            default:phase<=IDLE;
        endcase
    end
    initial if(BACKUP_CHUNK_BYTES<8 || BACKUP_CHUNK_BYTES>(1<<ADDRESS_BITS) ||
        (BACKUP_CHUNK_BYTES & (BACKUP_CHUNK_BYTES-1))!=0)$error("Invalid save backup chunk size");
endmodule

// Write the working save back to the cartridge without user action.
// Game writes are committed after a quiet interval, and any unsaved change
// is committed before a quit or reset is allowed to proceed.
// A Memory restore replaces the working save without touching the cartridge.
// Automatic writes pause from the first restored word until the restore
// completes successfully, then resume with the next game write. A partial
// or failed restore therefore never reaches the cartridge.
// A failed write keeps the change unsaved. It is retried after the next
// game write, and once more before a quit or reset, so a persistently
// failing cartridge cannot hold the Pocket's quit indefinitely. While the last
// write has failed, a quit does not try again: the failure already
// went to the CODE-unsaved.sav file, which needs APF commands that the
// Pocket does not answer while it waits to reset, so the retry held the quit
// until the Pocket gave up with a framework error.
module gba_gamepak_save_scheduler #(
    parameter integer QUIET_TICKS=8
)(
    input wire clk,enable,ready,tick,guest_write,restore_write,restore_done,
    input wire reset_pending,busy,
    input wire [2:0] result,
    output wire start,pending,reset_block,
    output reg restored=0,
    // The last write did not reach the cartridge; drops at the next game save.
    output wire write_failed,
    output wire [3:0] status
);
    localparam integer TICK_BITS=$clog2(QUIET_TICKS+1);
    localparam [3:0] READY=0, SAVING=6, WORKING_COPY=7, UNAVAILABLE=8, QUEUED=10;
    localparam [2:0] SUCCESS=1;
    reg [TICK_BITS-1:0] quiet=0;
    reg dirty=0,active=0,finished=0,failed=0,reset_tried=0,gave_up=0;
    assign write_failed=failed;
    wire unsaved=!restored && (dirty || guest_write);
    wire settled=!failed && !guest_write && quiet==QUIET_TICKS;
    wire flush=reset_pending && !reset_tried && !gave_up;
    wire eligible=enable && ready && !restore_write && unsaved;
    assign start=eligible && !busy && !active && (settled || flush);
    assign pending=enable && (active || unsaved);
    assign reset_block=enable && (active || (flush && eligible));
    // Report a cartridge commit result only once the commit has finished.
    assign status=!enable ? UNAVAILABLE : active ? SAVING : restored ? WORKING_COPY :
        failed ? {1'b0,result} : unsaved ? QUEUED : finished ? {1'b0,result} : READY;

    always @(posedge clk)begin
        if(!enable)begin
            dirty<=0;active<=0;restored<=0;finished<=0;failed<=0;quiet<=0;gave_up<=0;
        end else if(restore_write)begin
            restored<=1;dirty<=0;finished<=0;failed<=0;quiet<=0;
        end else if(restored)begin
            if(restore_done)restored<=0;
        end else if(start)begin
            // The controller includes any guest write that drains before it
            // acquires its lock, and keeps the lock through verification.
            active<=1;dirty<=1;finished<=0;quiet<=0;
            if(reset_pending)reset_tried<=1;
        end else if(active)begin
            if(!busy)begin
                active<=0;finished<=1;
                if(result==SUCCESS)begin dirty<=0;failed<=0;gave_up<=0;end
                else begin failed<=1;gave_up<=1;end
            end
        end else if(guest_write)begin
            dirty<=1;failed<=0;quiet<=0;
        end else if(dirty && tick && quiet!=QUIET_TICKS)quiet<=quiet+1'b1;
        if(!reset_pending)reset_tried<=0;
    end
endmodule
