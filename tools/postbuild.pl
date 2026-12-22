#!/usr/bin/perl
use strict;
use warnings;
use lib (($ENV{SDK} || "../pcgeos-1-sdk-v2") . "/tools/lib");
use PCGEOS::Geos1::Format qw(from_bytes);
use PCGEOS::Geos1::Writer qw(build_geode);
use PCGEOS::Ensemble12::Objects qw(object_block text_moniker SAME_BLOCK);
use File::Basename qw(dirname);

my ($in, $out, $icon_dir, $w, $h, $lang) = @ARGV;
die "usage: postbuild.pl input.geo output.geo icon_dir width height [de|en]\n" unless $h;
$lang //= 'de';
# Visible texts of menus and dialogs (GEOS charset: \x9a o-umlaut, \x9f
# u-umlaut, \xa7 sz). Mnemonic = position of the underlined letter.
my %T = $lang eq 'en' ? (
    game=>'Game', restart=>'Restart Level', undo=>'Undo', solve=>'Show Solution',
    lvl=>'Level', first=>'First Level', prev=>'Previous Level', next=>'Next Level', max=>'Highest Level',
    help=>'Help', helpitem=>'Sokoban Help', up=>'Page Up', down=>'Page Down',
    close=>'Close', info=>'About Sokoban', quit=>'Exit',
) : (
    game=>'Spiel', restart=>'Neu starten', undo=>"Zug zur\x9fck", solve=>"L\x9asung zeigen",
    lvl=>'Level', first=>'Erstes Level', prev=>'Voriges Level', next=>"N\x8achstes Level", max=>"H\x9achstes Level",
    help=>'Hilfe', helpitem=>'Hilfe zu Sokoban', up=>'Seite hoch', down=>'Seite runter',
    close=>"Schlie\xa7en", info=>"Info \x9fber Sokoban", quit=>'Verlassen',
);
# Info dialog: size of the drawing area - must match INFO_W/INFO_H in
# app/sokoban.nasm.
my ($info_w,$info_h)=(300,262);
sub slurp { open my $f, '<:raw', $_[0] or die "$_[0]: $!"; local $/; <$f> }
sub set16 { my ($r,$at,$v)=@_; substr($$r,$at,2)=pack('v',$v) }
sub base {
    my ($ord,%o)=@_;
    pack('v14',0x3000,$ord,0,8,0,0,@{$o{sibling}//[0,0]},
      @{$o{child}//[0,0]},$o{moniker}//0,$o{accel}//0,$o{hints}//0,$o{states}//0xc000)
}
sub moniker { my ($text,$mn)=@_; pack('vvCC',1,0,0,$mn//0xff).$text."\0" }

my $g = from_bytes(slurp($in), $in);
my @res = map {{ data=>$_->{data}, flags=>$_->{flags},
    relocations=>[map {[$_->{info},$_->{extra},$_->{offset}]} @{$_->{relocations}}] }}
    @{$g->{resources}};
die "expected the 5 ensemble12 resources\n" unless @res == 5;

my $nm = ord(substr($res[1]{data},0x46,1));
die "process methods overlap the application data\n" if 0x52+6*$nm > 0xAE;
my $code = $res[2]{data};
my $vt = index($code,'G1VISCLS');
die "G1VISCLS table missing\n" if $vt < 0;
my $vn = unpack('v',substr($code,$vt+8,2));
my @vm = unpack("v$vn",substr($code,$vt+10,2*$vn));
my @vh = unpack("v$vn",substr($code,$vt+10+2*$vn,2*$vn));
my $vis_class = 0x100;
{
    my $dg = $res[1]{data};
    die "DGROUP must be 256 bytes\n" unless length($dg)==0x100;
    my $cls=pack('v9',0xa3,0xa3,4,$vn,0x56,0,0,0,0x0300).pack("v$vn",@vm);
    my @rel=([0x11,0,$vis_class],[0x12,0,$vis_class+2]);
    for my $i (0..$vn-1) {
        push @rel,[0x22,0,$vis_class+length($cls)+2];
        $cls.=pack('vv',$vh[$i],2);
    }
    $cls.="\0" x ((16-length($cls)%16)%16);
    $res[1]{data}=$dg.$cls;
    push @{$res[1]{relocations}},@rel;
    substr($res[1]{data},0x14,2)=pack('v',length($res[1]{data}));
}

my ($primary_h,$title_h,$view_h,$app_h)=(0x24,0x26,0x28,0x24);
my $vis_res=11; # resources 5 through 10 are the six app icon monikers
my $primary=base(88,sibling=>[$app_h|1,0x1004],child=>[$view_h,SAME_BLOCK],moniker=>$title_h)."\0" x 5;
set16(\$primary,0x1c,0x22); set16(\$primary,0x1e,0x80);
my $mkview=sub {
    my ($sib,$vw,$vh)=@_;
    $vw//=$w; $vh//=$h;
    my $v=base(75,sibling=>$sib); $v.="\0" x (71-length($v));
    my %f=(0x20=>1,0x24=>1,0x2a=>15,0x2e=>0x8000,0x32=>$vw,0x34=>$vh,
      0x36=>$vw,0x38=>$vh,0x3a=>10,0x3c=>10,0x3e=>20,0x40=>15,0x44=>0x1000);
    set16(\$v,$_,$f{$_}) for keys %f;
    substr($v,0x46,1)=pack('C',1);
    return $v;
};
my $check=object_block(3,{
    $primary_h=>[$primary,3],
    $title_h=>[text_moniker($g->{long_name}),2],
    $view_h=>[$mkview->([$primary_h|1,SAME_BLOCK]),7]
},6);
die "interface block differs from the SDK output\n" unless $check eq $res[3]{data};

my ($filemenu,$filemenu_m,$filemenu_hints)=(0x2a,0x2c,0x2e);
# Menu "Spiel": the actions go to the custom VisContent object.
my @file_items=([$T{restart},0x0c20,0],[$T{undo},0x0c21,0],[$T{solve},0x0c22,0]);
my @file_chunks=map { [0x30+$_*4,0x32+$_*4] } 0..$#file_items;
my ($fontmenu,$fontmenu_m,$fontmenu_hints)=(0x44,0x46,0x48);
# Menu "Level".
my @font_items=([$T{first},0x0c10],[$T{prev},0x0c11],[$T{next},0x0c12],[$T{max},0x0c13]);
my @font_chunks=map { [0x4a+$_*4,0x4c+$_*4] } 0..$#font_items;
my ($tb,$tb_hints)=(0x74,0x72);
# Help menu and help window, taken over from GeoZeit (tools/postbuild.pl there):
# a GenInteraction (attrs 0x42) in the "Hilfe" menu opens by itself as a
# dialog; inside a GenTextDisplay with character and paragraph runs (built by
# tools/gen_helptext.py from tools/help_de.txt) and the buttons Seite hoch /
# Seite runter (0x226B/0x226C to the text) and Schliessen.
my ($hm,$hm_m,$hm_hints,$ht,$ht_m)=(0x76,0x78,0x7a,0x7c,0x7e);
my %H=(dlgh=>0x80,text=>0x82,texth=>0x84,txt=>0x86,crun=>0x88,cel=>0x8a,prun=>0x8c,pel=>0x8e,
       bar=>0x90,barh=>0x92,up=>0x94,upm=>0x96,dn=>0x98,dnm=>0x9a,cl=>0x9c,clm=>0x9e);
my $help_dir=dirname($out);
# "Info ueber Net" (last item of the game menu) and the info dialog as in
# BeispielApp 2.4 (taken over via Rechner 1.1, tools/postbuild.pl there).
# There is no file menu. Tested in GeoWorks 1.28: with the file-menu hint
# 0x4047 the UI renames the menu to "Datei" (and adds "Verlassen"), so the
# game menu keeps the plain menu hint and its own name "Spiel"/"Game".
my ($info,$info_m)=(0xa0,0xa2);
my %I=(grp=>0xaa,dlg=>0xac,dlg_m=>0xae,dlg_h=>0xb0,
       iview=>0xb2,bar=>0xb4,bar_h=>0xb6,ok=>0xb8,ok_m=>0xba,ok_h=>0xbc);
# Window size at startup fitted to the board: window hint 0x4041 with 7,2 on
# the primary, as in Schnecke, Rechner and Zeichensatz Tabelle 1.0. Without it
# GeoWorks opens the main window almost screen-sized.
my $primary_hints=0xbe;
# "Verlassen F3" at the end of the game menu, in its own sub-group (separator
# line). Copied from the exit trigger that MOTIF.GEO (GeoWorks 1.28) puts into
# the file menu: GenTrigger, accelerator 0x0F82 = F3, message 0x001A
# (MSG_META_QUIT). Here it goes to the application object (chunk 0x24 in
# resource 4).
my %Q=(grp=>0xc0,trig=>0xc2,mon=>0xc4);
# hints of the view: it grows with the window (as Sandfall)
my $view_hints=0xc6;
my $last_chunk=$view_hints;   # D_DLG in app/sokoban.nasm = $I{dlg}
set16(\$primary,0x18,$primary_hints);
my $view=$mkview->([$filemenu,SAME_BLOCK]);
# The view fills the window (maximum 10000, hints 0x4015/0x4014, attributes
# 0xD010) as in Sandfall / GeoMaler. The window hint 7,2 on the primary keeps
# the start size near the preferred $w x $h.
set16(\$view,0x2e,0xd010);
set16(\$view,0x42,0x22);
set16(\$view,0x44,0x1000|$vis_res);
set16(\$view,0x36,10000);
set16(\$view,0x38,10000);
set16(\$view,0x18,$view_hints);
my %chunks=(
    $primary_h=>[$primary,3],
    $title_h=>[text_moniker($g->{long_name}),2],
    $view_h=>[$view,7],
    $filemenu=>[base(80,sibling=>[$fontmenu,SAME_BLOCK],child=>[$file_chunks[0][0],SAME_BLOCK],moniker=>$filemenu_m,hints=>$filemenu_hints).pack('C',2),3],
    $filemenu_m=>[moniker($T{game},0),2],
    $filemenu_hints=>[pack('vv',0x4005,4),2],
    $fontmenu=>[base(80,sibling=>[$hm,SAME_BLOCK],child=>[$font_chunks[0][0],SAME_BLOCK],moniker=>$fontmenu_m,hints=>$fontmenu_hints).pack('C',2),3],
    $fontmenu_m=>[moniker($T{lvl},0),2],
    $fontmenu_hints=>[pack('vv',0x4005,4),2],
    $view_hints=>[pack('v4',0x4015,4,0x4014,4),2]
);
# A real GEOS toolbar, with native GenTrigger buttons. GeoZeit uses the same
# GenInteraction/GenTrigger pattern rather than drawing button-looking text.
my @tools=([$T{restart},0x0c20],[$T{undo},0x0c21],[$T{next},0x0c12]);
# Buttons from chunk 0x5c on (3 x 4 bytes, below the toolbar group at 0x74).
my $tool0=0x5c;
$chunks{$tb}=[base(80,sibling=>[$I{grp},SAME_BLOCK],child=>[$tool0,SAME_BLOCK],hints=>$tb_hints).pack('C',2),3];
$chunks{$tb_hints}=[pack('vv',0x402b,4),2];
for my $i (0..$#tools) {
    my ($label,$msg)=@{$tools[$i]};
    my $th=$tool0+4*$i; my $mh=$th+2;
    my $sibling=$i<$#tools ? [$th+4,SAME_BLOCK] : [$tb|1,SAME_BLOCK];
    $chunks{$th}=[base(68,sibling=>$sibling,moniker=>$mh,states=>0xc004).pack('vvv',0x22,0x1000|$vis_res,$msg),7];
    $chunks{$mh}=[moniker($label,0xff),2];
}
for my $i (0..$#file_items) {
    my ($label,$msg,$mnemonic)=@{$file_items[$i]};
    my ($trigger,$mh)=@{$file_chunks[$i]};
    my $sibling=$i<$#file_items ? [$file_chunks[$i+1][0],SAME_BLOCK] : [$info,SAME_BLOCK];
    $chunks{$trigger}=[base(68,sibling=>$sibling,moniker=>$mh,states=>0xc004).pack('vvv',0x22,0x1000|$vis_res,$msg),7];
    $chunks{$mh}=[moniker($label,$mnemonic),2];
}
for my $i (0..$#font_items) {
    my ($label,$msg)=@{$font_items[$i]};
    my ($trigger,$mh)=@{$font_chunks[$i]};
    my $sibling=$i<$#font_items ? [$font_chunks[$i+1][0],SAME_BLOCK] : [$fontmenu|1,SAME_BLOCK];
    # Send the size choice to the custom VisContent object (the game board).
    $chunks{$trigger}=[base(68,sibling=>$sibling,moniker=>$mh,states=>0xc004).pack('vvv',0x22,0x1000|$vis_res,$msg),7];
    $chunks{$mh}=[moniker($label,0),2];
}
$chunks{$hm}=[base(80,sibling=>[$tb,SAME_BLOCK],child=>[$ht,SAME_BLOCK],moniker=>$hm_m,hints=>$hm_hints).pack('C',2),3];
$chunks{$hm_m}=[moniker($T{help},0),2];
$chunks{$hm_hints}=[pack('vv',0x4005,4),2];
$chunks{$ht}=[base(80,sibling=>[$hm|1,SAME_BLOCK],child=>[$H{text},SAME_BLOCK],moniker=>$ht_m,hints=>$H{dlgh}).pack('C',0x42),3];
$chunks{$ht_m}=[moniker($T{helpitem},0),2];
$chunks{$H{dlgh}}=[pack('v8',0x4041,0x10,0x10c7,0x1081,0,0,0x8300,0x8300),2];
$chunks{$H{text}}=[base(85,sibling=>[$H{bar},SAME_BLOCK],hints=>$H{texth}).pack('v10',$H{txt},$H{crun},$H{prun},0,0,0x00c2,0xffff,0,0x01c0,16).pack('CC',0x22,0xc2),3];
$chunks{$H{texth}}=[pack('v4',0x4200,8,0x600f,0),2];
$chunks{$H{$_}}=[slurp("$help_dir/help_$_.bin"),2] for qw(txt crun cel prun pel);
$chunks{$H{bar}}=[base(80,sibling=>[$ht|1,SAME_BLOCK],child=>[$H{up},SAME_BLOCK],hints=>$H{barh}).pack('C',0x82),3];
$chunks{$H{barh}}=[pack('vv',0x4042,4),2];
$chunks{$H{up}}=[base(68,sibling=>[$H{dn},SAME_BLOCK],moniker=>$H{upm}).pack('vvv',$H{text},SAME_BLOCK,0x226b),3];
$chunks{$H{upm}}=[moniker($T{up},0xff),2];
$chunks{$H{dn}}=[base(68,sibling=>[$H{cl},SAME_BLOCK],moniker=>$H{dnm}).pack('vvv',$H{text},SAME_BLOCK,0x226c),3];
$chunks{$H{dnm}}=[moniker($T{down},0xff),2];
# ESC closes the help window: moniker byte 0xFE marks the cancel button, plus
# the ESC accelerator 0x0F1B (as in Zeichensatz Tabelle 1.0 and the OK button
# of the info dialog).
$chunks{$H{cl}}=[base(68,sibling=>[$H{bar}|1,SAME_BLOCK],moniker=>$H{clm},accel=>0x0f1b,states=>0xc080).pack('vvv',0,0,0),3];
$chunks{$H{clm}}=[moniker($T{close},0xfe),2];
# "Info ueber Net" goes to the process (MSG 0x0c03), not to the Vis object.
$chunks{$info}=[base(68,sibling=>[$Q{grp},SAME_BLOCK],moniker=>$info_m,states=>0xc004).pack('vvv',0,0x1000,0x0c03),7];
$chunks{$info_m}=[moniker($T{info},0),2];
# Info dialog: GenSummons in an invisible group; inside the GenView (output =
# process, it draws text and logo) and the reply bar with "OK" (default
# button; moniker byte 0xFE = cancel button: ESC triggers it).
$chunks{$I{grp}}=[base(80,sibling=>[$primary_h|1,SAME_BLOCK],child=>[$I{dlg},SAME_BLOCK]).pack('C',0x0c),3];
$chunks{$I{dlg}}=[base(84,sibling=>[$I{grp}|1,SAME_BLOCK],child=>[$I{iview},SAME_BLOCK],moniker=>$I{dlg_m},hints=>$I{dlg_h}).pack('C12',0x62,(0)x10,0x80),3];
$chunks{$I{dlg_m}}=[moniker($T{info},0xff),2];
$chunks{$I{dlg_h}}=[pack('v4',0x401d,4,0x402a,4),2];
$chunks{$I{iview}}=[$mkview->([$I{bar},SAME_BLOCK],$info_w,$info_h),7];
$chunks{$I{bar}}=[base(80,sibling=>[$I{dlg}|1,SAME_BLOCK],child=>[$I{ok},SAME_BLOCK],hints=>$I{bar_h}).pack('C',0x02),3];
$chunks{$I{bar_h}}=[pack('vv',0x4042,4),2];
$chunks{$I{ok}}=[base(68,sibling=>[$I{bar}|1,SAME_BLOCK],moniker=>$I{ok_m},accel=>0x0f1b,hints=>$I{ok_h},states=>0xc080).pack('vvv',0,0x1000,0x0c04),7];
$chunks{$I{ok_m}}=[moniker('OK',0xfe),2];
$chunks{$I{ok_h}}=[pack('vv',0x4003,4),2];
$chunks{$primary_hints}=[pack('v2',0x4041,8).pack('v2',7,2),2];
$chunks{$Q{grp}}=[base(80,sibling=>[$filemenu|1,SAME_BLOCK],child=>[$Q{trig},SAME_BLOCK]).pack('C',2),3];
$chunks{$Q{trig}}=[base(68,sibling=>[$Q{grp}|1,SAME_BLOCK],moniker=>$Q{mon},accel=>0x0f82).pack('vvv',$app_h,0x1004,0x001a),7];
$chunks{$Q{mon}}=[moniker($T{quit},0),2];
die "help chunks overlap the info dialog\n" if $H{clm}>=$info;
die "game menu chunks overlap the size menu\n" if $file_chunks[-1][1]>=$fontmenu;
die "size menu chunks overlap the toolbar\n" if $font_chunks[-1][1]>=$tool0;
die "toolbar buttons overlap the toolbar group\n" if $tool0+4*$#tools+2>=$tb_hints;
$chunks{$view_h}[0]=$view;
my $chunk_count=($last_chunk+2-0x20)/2;
$chunk_count++ if $chunk_count%2;
$res[3]{data}=object_block(3,\%chunks,$chunk_count);

# Application icon monikers generated from icon/icon_sokoban.pcx.
my $token=pack('H*',substr($g->{token_hex},0,8));
my $app=pack('v14',0x3000,71,0,8,0,0,0,0,0x24,0x1003,0x2a,0,0,0x4000);
$app.="\0" x (198-length($app));
set16(\$app,28,0x28); substr($app,30,4)=$token; substr($app,197,1)=pack('C',0x80);
my @icon_types=([5,0x20c6],[6,0x20c1],[7,0x10c6],[8,0x10c1],[9,0x20e1],[10,0x10e1]);
my $icon_list=pack('vvv',0x1081,0x26,0x4000);
$icon_list.=pack('vvv',$_->[1],0x22,0x1000|$_->[0]) for @icon_types;
$res[4]{data}=object_block(4,{
    0x24=>[$app,3], 0x26=>[text_moniker($g->{long_name}),2],
    0x28=>[pack('v4',0x24,0x1003,0,0),2], 0x2a=>[$icon_list,2]
},6);
for my $it (@icon_types) {
    my ($resid)=@$it;
    my $blk=object_block($resid,{0x22=>[slurp("$icon_dir/mon_$resid.bin"),2]},2);
    substr($blk,4,2)=pack('v',0xc000);
    push @res,{data=>$blk,flags=>0x1c7a,relocations=>[[0x23,0,0]]};
}

my $inst=pack('H*','01600000060000000000f3018f01d878f000000000000000000000000000000000020000000000000046000d1000000000000000000000000000aa00a900000000000000ac00ab00000000000000b200b100000000000000b400b300');
my $at=index($inst,pack('vv',0x46,0x100d));
die "view link not found in the Vis instance\n" if $at<0;
substr($inst,$at,4)=pack('vv',0x28,0x1003);
substr($inst,10,4)=pack('vv',3999,2999);   # bounds of the content (GeoMaler)
my $vis=object_block($vis_res,{0x22=>[$inst,3]},2);
my $fp=unpack('v',substr($vis,0x20,2));
substr($vis,$fp+1,1)=pack('C',3);
push @res,{data=>$vis,flags=>0x41a,relocations=>[[0x23,0,0]]};

my $new=build_geode(
    name=>$g->{name}, extension=>$g->{extension}, long_name=>$g->{long_name},
    token=>pack('H*',substr($g->{token_hex},0,8)), attributes=>$g->{attributes},
    file_type=>1, release=>$g->{release}, protocol=>$g->{protocol},
    kernel_protocol=>$g->{kernel_protocol}, udata_size=>4096, resources=>\@res,
    imports=>[map {{name=>$_->{name},attributes=>$_->{attributes},protocol=>$_->{protocol}}} @{$g->{imports}}],
    process_class=>[1,0x40], application_object=>[4,0x24], exports=>[[1,$vis_class]]
);
open my $f,'>:raw',$out or die "$out: $!";
print $f $new->{raw}; close $f;
printf "%s: %d bytes, %d resources, Vis input class and application icon installed\n",$out,length($new->{raw}),scalar @res;

