extends Control

# Stamped emblems share a 64-unit die. Smaller marks use the same silhouettes.
var icon_id := "":
	set(value):
		icon_id = value
		queue_redraw()

const LIGHT := Color("#ffedc0")
const HONEY := Color("#efba72")
const JADE := Color("#82b9a2")
const MINT := Color("#c7e0bf")
const INK := Color("#283f3e")
const SLATE := Color("#79929a")

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func face(coords: Array, color: Color) -> void:
	var p := PackedVector2Array()
	for i in range(0,coords.size(),2):
		p.append(Vector2(coords[i],coords[i+1]))
	draw_colored_polygon(p,color)

func stroke(a: Vector2,b: Vector2,color: Color,weight := 2.0) -> void:
	draw_line(a,b,color,weight,true)

func gem(x: float,y: float,r: float,c: Color) -> void:
	face([x,y-r,x+r*.72,y,x,y+r,x-r*.72,y],c)
	face([x,y-r,x+r*.72,y,x,y+r,x+r*.15,y],c.darkened(.34))

func spark(x: float,y: float,r: float) -> void:
	face([x,y-r,x+r*.24,y-r*.23,x+r,y,x+r*.22,y+r*.2,x,y+r,x-r*.18,y+r*.22,x-r,y,x-r*.22,y-r*.2],LIGHT)

func _draw() -> void:
	var k := minf(size.x,size.y)/64.0
	draw_set_transform(size*.5,0,Vector2(k,k))
	match icon_id:
		"market":
			face([-24,-14,24,-14,20,0,-20,0],HONEY)
			face([-19,0,19,0,19,22,-19,22],JADE)
			stroke(Vector2(-10,-14),Vector2(-10,0),LIGHT,4)
			stroke(Vector2(9,-14),Vector2(9,0),LIGHT,4)
			face([-24,-14,-17,-25,17,-25,24,-14],MINT)
		"guild":
			face([-21,-24,21,-24,20,3,13,17,0,26,-13,17,-20,3],SLATE)
			face([-17,-20,17,-20,16,2,10,13,0,21,-10,13,-16,2],JADE)
			stroke(Vector2(-9,10),Vector2(11,-12),LIGHT,4)
			stroke(Vector2(-12,3),Vector2(-2,14),HONEY,3)
		"inn","hunter_stew":
			face([-25,0,25,0,18,19,7,24,-7,24,-18,19],HONEY)
			stroke(Vector2(-18,3),Vector2(18,3),LIGHT,3)
			draw_arc(Vector2(-8,-12),6,PI*.5,PI*1.5,12,MINT,2,true)
			draw_arc(Vector2(8,-14),6,-PI*.5,PI*.5,12,MINT,2,true)
		"hearth":
			face([-25,14,-18,4,18,4,25,14,20,25,-20,25],SLATE)
			face([-12,5,-15,-4,-7,-14,-3,-6,5,-27,6,-11,14,-8,15,3,7,12,-5,12],HONEY)
			face([-6,6,0,-8,3,0,8,4,4,11,-3,11],LIGHT)
		"trail_tonic":
			face([-7,-25,7,-25,7,-15,16,-5,17,19,11,24,-11,24,-17,19,-16,-5,-7,-15],LIGHT)
			face([-12,0,12,0,13,18,8,20,-8,20,-13,18],JADE)
			stroke(Vector2(-8,-24),Vector2(8,-24),HONEY,4)
		"moonlight_slash":
			face([-22,18,-17,4,-6,-9,10,-20,26,-21,15,-16,3,-5,-8,9,-15,24],JADE)
			face([-22,18,-17,4,-6,-9,10,-20,26,-21,5,-11,-8,2],LIGHT)
			spark(14,6,6)
		"starlight_dagger":
			face([-11,8,11,-18,24,-23,18,-8,-6,13],LIGHT)
			face([-6,13,24,-23,18,-8],SLATE)
			stroke(Vector2(-16,4),Vector2(-1,17),HONEY,4)
			stroke(Vector2(-10,10),Vector2(-20,23),HONEY,4)
			spark(16,13,5)
		"guardian_rune_orb","rune_altar","pity","bracelet":
			draw_arc(Vector2.ZERO,22,0,TAU,40,JADE,1.7,true)
			gem(0,0,20,MINT)
			gem(-19,10,5,HONEY)
			gem(19,-10,5,HONEY)
		"ancient_lightning":
			face([3,-25,19,-24,6,-5,18,-6,-10,25,-3,5,-17,7],HONEY)
			face([3,-25,12,-25,-2,-2,-17,7],LIGHT)
			spark(18,10,4)
		"thorn_whip","wardens_vine_tail":
			var line := PackedVector2Array([Vector2(-22,17),Vector2(-7,18),Vector2(9,9),Vector2(15,-4),Vector2(11,-13),Vector2(2,-16),Vector2(-9,-13),Vector2(-13,-5),Vector2(-9,1),Vector2(-2,0)])
			draw_polyline(line,JADE,3.8,true)
			face([-7,17,-3,6,1,14],MINT)
			face([13,2,23,-4,16,9],MINT)
			face([7,-15,5,-24,12,-13],MINT)
		"sylph_flame","wisp_ash":
			face([-16,14,-19,4,-13,-9,-10,-1,-4,-14,6,-25,5,-10,15,-13,12,-5,20,1,18,12,8,21,-4,23],HONEY)
			face([-10,14,-7,3,-3,7,5,-9,6,1,11,7,9,16,1,22],LIGHT)
		"head":
			face([-23,8,-20,-8,-10,-19,6,-21,18,-13,23,0,23,12,11,18,9,7,0,9,-9,6,-12,18],SLATE)
			face([-22,8,-13,-4,-4,-8,0,-19,-12,-16,-20,-8],MINT)
			stroke(Vector2(-11,0),Vector2(12,1),LIGHT,3)
			gem(0,-5,6,HONEY)
		"body":
			face([-16,-19,-7,-20,0,-14,7,-20,17,-18,23,-6,14,-1,12,15,0,23,-13,15,-14,-1,-24,-7],JADE)
			face([-15,-18,-7,-18,0,-12,0,20,-11,13,-12,-2,-22,-7],MINT)
			face([-10,0,0,5,11,0,9,5,0,10,-8,6],HONEY)
		"accessory","edeline_rune_core":
			draw_arc(Vector2(0,-11),14,-.2,PI+.2,24,HONEY,2.6,true)
			gem(0,7,17,HONEY)
			gem(0,6,11,JADE)
		"forge","blacksmith","sword":
			face([-24,0,22,0,18,8,9,11,4,12,3,17,12,20,12,23,-13,23,-13,20,-5,17,-6,11,-14,9],SLATE)
			face([-24,0,22,0,18,4,-16,5],MINT)
			stroke(Vector2(-4,-8),Vector2(11,-22),HONEY,4)
			face([-15,-11,-7,-19,4,-9,-3,-2],LIGHT)
			spark(15,-8,4)
		"facilities":
			face([-24,-3,-11,-18,3,-4,3,18,-22,18],JADE)
			face([-26,-2,-11,-21,6,-3,1,-2,-11,-14,-21,0],HONEY)
			face([2,2,14,-11,25,2,23,2,23,18,3,18],MINT)
			face([-13,6,-5,6,-5,18,-13,18],INK)
		"alchemy_lab","slime_gel":
			face([-7,-22,7,-22,7,-17,4,-16,4,-5,18,12,17,20,12,23,-13,23,-19,18,-18,12,-4,-5,-4,-16,-7,-17],LIGHT)
			face([-11,6,-4,8,3,5,10,6,16,14,14,19,-12,19,-15,15],JADE)
			draw_circle(Vector2(-4,12),2.4,MINT)
		"codex":
			face([-23,-18,-8,-19,0,-14,8,-19,23,-18,23,17,8,16,0,21,-8,16,-23,17],HONEY)
			face([-19,-14,-9,-15,-2,-11,-2,15,-9,11,-19,12],MINT)
			face([2,-11,10,-15,19,-14,19,12,10,11,2,15],LIGHT)
		"lock":
			draw_arc(Vector2(0,-3),11,PI,TAU,28,HONEY,4,true)
			face([-16,-1,16,-1,16,17,11,21,-11,21,-16,17],HONEY)
			draw_circle(Vector2(0,7),3,INK)
			stroke(Vector2(0,8),Vector2(0,13),INK,2.5)
		"gold":
			draw_circle(Vector2.ZERO,20,HONEY)
			draw_arc(Vector2.ZERO,15,0,TAU,36,LIGHT,2,true)
			gem(0,0,10,Color("#a96f40"))
		"shattered_moon_antler","briar_fang","boar_tusk":
			face([-11,24,-6,1,-18,-17,-9,-12,-2,-3,1,-12,-3,-24,3,-19,6,-12,14,-19,22,-20,12,-10,7,-1,3,13,-2,23],LIGHT)
		"mossy_rune_carapace","stonekin_chunk","corrupted_iron":
			face([-23,-4,-11,-18,9,-19,22,-5,17,15,3,23,-15,17],SLATE)
			face([-23,-4,-11,-18,9,-19,4,-3,-12,6],JADE)
			gem(3,3,9,HONEY)
		_:
			gem(0,0,19,MINT)
			gem(-16,10,8,JADE)
			spark(16,-13,5)
