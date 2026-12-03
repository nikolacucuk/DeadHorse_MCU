read_db /workspace/asic/librelane/runs/RUN_2026-11-19_09-53-13_BANK_SELECT/27-openroad-globalplacement/chip_top.odb
set block [ord::get_db_block]
set net [$block findNet _19171_]
if {$net eq "NULL"} {
    error "net _19171_ not found"
}
puts "NET [$net getName]"
foreach iterm [$net getITerms] {
    set inst [$iterm getInst]
    set bbox [$inst getBBox]
    puts "PIN [$inst getName]/[[$iterm getMTerm] getName] MASTER [[$inst getMaster] getName] IO [$iterm getIoType] BOX [$bbox xMin],[$bbox yMin],[$bbox xMax],[$bbox yMax]"
}
exit
