# Memories register access: gba_state_register_access holds register_addr
# stable for one settling clock before it samples register_valid, writes or
# shifts, so every use of the address has two CPU clocks.
# The APU and PSG detect a stable address by comparing it with a copy taken
# every clock; those copies keep the ordinary one-cycle requirement.
set state_register_addr [get_keepers -nowarn {*gba_state_register_access:registers|register_addr[*]}]
set state_address_detectors [get_keepers -nowarn {*gba_apu:apu|last_state_addr[*] *gba_apu:apu|fifo_state_ready *gba_psg:psg|last_state_addr[*] *gba_psg:psg|wave_state_ready}]
if {[get_collection_size $state_register_addr] != 16} {
    error "Unexpected Memories register address endpoints: [get_collection_size $state_register_addr]"
}
set_multicycle_path -setup -end 2 -from $state_register_addr
set_multicycle_path -hold -end 1 -from $state_register_addr
if {[get_collection_size $state_address_detectors] > 0} {
    set_multicycle_path -setup -end 1 -from $state_register_addr -to $state_address_detectors
    set_multicycle_path -hold -end 0 -from $state_register_addr -to $state_address_detectors
}
