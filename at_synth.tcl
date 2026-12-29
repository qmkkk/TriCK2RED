set root [file dirname [file normalize [info script]]]
set_param general.maxThreads 2
set device xc7a100tcsg324-1
foreach desc $argv {
  lassign [split $desc @] tag period dut files
  set folder [file join $root run $tag]
  if {[file exists $folder]} {error "Archive exists: $folder"}
  file mkdir $folder
  cd $folder
  set fp [open [file join $root source ooc.xdc] r]
  set constraints [string map [list 4.000 $period] [read $fp]]
  close $fp
  set fp [open test.xdc w]; puts $fp $constraints; close $fp
  set start [clock seconds]
  create_project -in_memory -part $device
  set sources [list]
  foreach file [split $files +] {
    lappend sources [file join $root $file.v]
    file copy [file join $root $file.v] .
  }
  file copy [file join $root rtl shell.v] .
  read_verilog [concat $sources [file join $root rtl shell.v]]
  read_xdc test.xdc
  synth_design -verilog_define DUT=$dut -top registered -part $device -mode out_of_context -flatten_hierarchy rebuilt
set idx 0
set tally 0
foreach c [lsort [get_cells -hier -filter {REF_NAME == CARRY4}]] {
    set pins [lsort [get_pins -of_objects [get_cells $c] -filter {REF_PIN_NAME =~ O*}]]
    set nets {}
    foreach pin $pins {lappend nets [get_nets -quiet -of_objects [get_pins $pin]]}
    if {[get_property -quiet BUS_NAME [get_nets -quiet [lindex $nets 0]]] ne "" && [lsearch -exact $nets ""]<0} {continue}
    set path [string range $c 0 [string last "/" $c]]
    set base ${path}sim_sum_$idx
    set wires [create_net -from 3 -to 0 $base]
    puts "PACK $idx $c $nets"
    set i 0
    foreach p $pins old $nets {
        set new [get_nets [format {%s[%d]} $base $i]]
        if {$old ne ""} {
            set oldnet [get_nets $old]
            set contacts [get_pins -of_objects $oldnet]
            puts "MOVE $oldnet $contacts"
            if {[llength $contacts]<2} {error "empty net $oldnet"}
            disconnect_net -net $oldnet -objects $contacts
            connect_net -net $new -objects $contacts
            incr tally
        } else {
            connect_net -net $new -objects [get_pins $p]
        }
        incr i
    }
    set_property DONT_TOUCH true $wires
    incr idx
}
puts "COUNT $idx $tally"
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
  if {$ws>=0 && $wh>=0} {
    write_verilog -force -mode timesim -sdf_anno true timed.v
    write_sdf -force timed.sdf
    write_sdf -force -process_corner fast fast.sdf
  }
  set fd [open result.txt w]
  puts $fd "tool=[version -short] device=$device spec=$desc setup=$ws hold=$wh seconds=[expr {[clock seconds]-$start}]"
  close $fd
  close_project
}


