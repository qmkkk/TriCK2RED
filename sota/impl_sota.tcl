set root [file dirname [file normalize [info script]]]
set_param general.maxThreads 4
set device xc7a100tcsg324-1

foreach desc $argv {
    lassign [split $desc @] tag period dut shell_file rtl_file xdc_file
    set folder [file join $root run $tag]
    file mkdir $folder
    cd $folder

    set fp [open [file join $root verify $xdc_file] r]
    set constraints [string map [list 4.000 $period] [read $fp]]
    close $fp
    set fp [open test.xdc w]; puts $fp $constraints; close $fp

    set start [clock seconds]
    create_project -in_memory -part $device
    file copy -force [file join $root rtl $shell_file] .
    file copy -force [file join $root rtl $rtl_file] .
    read_verilog [list [file join $root rtl $rtl_file] [file join $root rtl $shell_file]]
    read_xdc test.xdc

    synth_design -verilog_define DUT=$dut -top registered -part $device -mode out_of_context -flatten_hierarchy rebuilt
    opt_design
    place_design
    route_design

    report_route_status -file route.rpt
    report_utilization -hierarchical -file hierarchy.rpt
    report_utilization -file utilization.rpt
    report_timing_summary -delay_type min_max -max_paths 5 -report_unconstrained -file timing.rpt
    report_drc -file drc.rpt
    write_checkpoint -force routed.dcp
    write_verilog -force -mode funcsim routed.v

    set setup [get_timing_paths -delay_type max -max_paths 1]
    set hold [get_timing_paths -delay_type min -max_paths 1]
    set ws [get_property SLACK $setup]
    set wh [get_property SLACK $hold]
    set fd [open result.txt w]
    puts $fd "tool=[version -short] device=$device spec=$desc setup=$ws hold=$wh seconds=[expr {[clock seconds]-$start}]"
    close $fd
    close_project
}
