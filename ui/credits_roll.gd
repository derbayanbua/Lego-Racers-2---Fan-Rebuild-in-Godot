# The names behind the original, rolling over the replay of the last race once the
# last boss is beaten (0x40C460 builds the list, 0x4084D4 moves it, 0x40C0CB
# starts it). A title or heading stands a tenth of the picture below the line before.
extends Control

const OriginalFont = preload("res://ui/original_font.gd")
const LegoStrings = preload("res://gameplay/story/lego_strings.gd")
# Keys of the string table: "=" title, "-" heading.
const ROLL: String = "=CRDH_ATD -CRDH_LPROG CRD_TIMS -CRDH_PSPROG CRD_STEVEB -CRDHPCPROG CRD_ROBB -CRDH_PROG CRD_NOD CRD_JAY CRD_DAVEC CRD_OLIVIER " \
	+ "CRD_GEOFFB CRD_GLENW -CRDH_SDPROG CRD_JON -CRDH_DES CRD_MIKEM CRD_NEILW -CRDH_LARTS CRD_CHADP -CRDH_ARTS CRD_ROBJ CRD_TONE " \
	+ "CRD_JIMMY CRD_OKSE CRD_JOHNDUN CRD_MATTALD -CRDH_2DARTS CRD_BENB -CRDH_ANIM CRD_ALANP CRD_BENB2 -CRDH_JPFMV CRD_JOHNDU2 " \
	+ "-CRDH_INTFMV CRD_ROBD -CRDH_SNDFX CRD_JOHNDAV -CRDH_PROD CRD_STU -CRDH_ASPROD CRD_GAV -CRDH_MAND CRD_CHRISG =CRDH_KABOOM " \
	+ "-CRDH_TDIR CRD_FREDG -CRDH_PR CRD_DENEL =CRDH_SILLY -CRDH_AUDIO CRD_JOHNH -CRDH_LMUS CRD_STAFFB -CRDH_MUS CRD_STEVEM " \
	+ "=CRDH_LEGO -CRDH_WWMD CRD_MARKL -CRDH_SENPRO CRD_ALEXCAM -CRDH_PROD2 CRD_DAVIDW -CRDH_ASPRO2 CRD_WAYNEG CRD_GARYS " \
	+ "=CRDH_LEGOQA -CRDH_GHEAD CRD_KEVINT -CRDH_GLEAD CRD_NICOLAS CRD_NICKBOD -CRD_TGLEAD CRD_ANDREWD -CRDH_LTESTS CRD_NEILD " \
	+ "CRD_STEPHM CRD_WARRENL CRD_DAVIDLA CRD_GARYMEL -CRDH_TESTS CRD_DWAYNEB CRD_MATM CRD_MARKW CRD_KARLF CRD_KIERONC CRD_EDDIEH " \
	+ "CRD_SALAMI CRD_ALEXS CRD_JONHUGH CRD_MATHEWI CRD_SEVANBA CRD_HUGOHIR CRD_WAYNEMA -CRDH_TECHS CRD_JAMESD CRD_JASONRE " \
	+ "CRD_ALEXMUN -CRDH_CODESP CRD_DESMOND CRD_THANKS5 CRD_THANKS6 CRD_THANKS7 =CRDH_LOC -CRDH_LOCMAN CRD_ISABM -CRDH_LOCTM " \
	+ "CRD_NEILM -CRDH_LOCCO CRD_GARYM CRD_EMMASUS -CRDH_LOCTST CRD_FRITZE CRD_NOAMH CRD_PASCO CRD_HICHAM CRD_CONRADD =CRDH_LOGICS " \
	+ "-CRDH_HLOG CRD_NICA -CRDH_LOGCTL CRD_ROBBOY =CRDH_INTMK -CRDH_MARKM CRD_SARAHR -CRDH_PRODM1 CRD_MARTINW -CRDH_PRODM2 " \
	+ "CRD_MARYJ -CRDH_MARKRM CRD_TIMP -CRDH_MARKAS CRD_NICOLA =CRDH_INTSAL -CRDH_GLOSAL CRD_LEAHK -CRDH_GLOBVP CRD_TOMSTON " \
	+ "=CRDH_ADDTHK CRD_THANKS1 CRD_THANKS2 CRD_THANKS3 CRD_THANKS4 CRD_MARKP CRD_PETEL CRD_MATTR CRD_GRAEMEW CRD_SOREN CRD_MORAT " \
	+ "CRD_NICKC CRD_GILLIAN CRD_DAVIDMA CRD_POCKETS CRD_DISC4 CRD_DISC5 CRD_DISC1 CRD_DISC2 CRD_DISC3 "
const LOOKS := {"=": [1.3, Color8(255, 90, 90)], "-": [1.2, Color8(255, 160, 0)], "": [1.0, Color8(195, 195, 255)]}
const LINE: float = 0.05 # height of a line of size 1, 0.3 of the strip on 480
const FIRST: float = 1.55
const SECONDS: float = 120.0 # 0x52F798
const WIDTH: float = 0.9 # 0x52F3F4

var done: bool = false
var moved: float = 0.0
var end: float = 0.0 # bottom of the last line
var rows: Array[Dictionary] = [] # {text, y, size, colour}


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var strings = LegoStrings.new()
	strings.load_language()
	end = FIRST
	for key: String in ROLL.split(" ", false):
		var kind: String = key[0] if key[0] in "=-" else ""
		if not kind.is_empty() and not rows.is_empty():
			end += 0.1
		rows.append({"text": strings.text(key.trim_prefix(kind)), "y": end, "size": LOOKS[kind][0], "colour": LOOKS[kind][1]})
		end += LINE * LOOKS[kind][0]


func roll(delta: float) -> void:
	# The list counts from 0.55, one picture further up, and half a picture more.
	moved += (end - 1.0 + 0.5) / SECONDS * delta
	done = end - moved < 0.0
	queue_redraw()


func _draw() -> void:
	var font: Font = OriginalFont.font()
	for row: Dictionary in rows:
		var y: float = row.y - moved
		if y > 1.0 or y + LINE * row.size < 0.0:
			continue
		var px: float = LINE * row.size * size.y
		var wide: float = font.get_string_size(row.text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x
		px *= minf(1.0, WIDTH * size.x / maxf(wide, 1.0))
		wide = font.get_string_size(row.text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x
		draw_string(font, Vector2((size.x - wide) * 0.5, y * size.y + font.get_ascent(int(px))), row.text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px), row.colour)
