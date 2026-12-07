extends RefCounted
## Planar swept body clearance for the tutorial's authored, kinematic actors.
## The same geometry follows moving door leaves/partitions and is used by
## player input, companion routing, choreography, knockback and QA.
const EPS := 0.002
const CELL := 0.30
var fixed: Array[Dictionary] = []
var moving: Array[Dictionary] = []
var routes: Dictionary = {}


func add_box(node: Node3D, center: Vector3, size: Vector3, label: String, animated := false, yaw := 0.0) -> void:
	var entry := {"node": node, "local": Transform3D(Basis(Vector3.UP,yaw),center), "size":size, "label":label}
	if animated:
		moving.append(entry)
	else:
		fixed.append(_world_box(entry))


func add_mesh(mesh: MeshInstance3D, label: String, animated := false) -> void:
	var bounds := mesh.mesh.get_aabb()
	add_box(mesh,bounds.get_center(),bounds.size,label,animated)


func _world_box(entry: Dictionary) -> Dictionary:
	var tr: Transform3D = entry.node.global_transform * entry.local
	var size: Vector3 = entry.size
	var x := Vector2(tr.basis.x.x,tr.basis.x.z)
	var z := Vector2(tr.basis.z.x,tr.basis.z.z)
	return {"center":Vector2(tr.origin.x,tr.origin.z), "x":x.normalized(), "z":z.normalized(),
		"half":Vector2(x.length()*size.x,z.length()*size.z)*.5, "label":entry.label,
		"bottom":tr.origin.y-absf(tr.basis.y.y)*size.y*.5,
		"top":tr.origin.y+absf(tr.basis.y.y)*size.y*.5}


func boxes() -> Array[Dictionary]:
	var result := fixed.duplicate()
	for entry in moving:
		if not entry.node.is_visible_in_tree(): continue
		var b := _world_box(entry)
		# A lowered partition is no longer in the actor's vertical body span.
		if entry.label == "fallen chief" or (b.top>.03 and b.bottom<1.35): result.append(b)
	return result


func _local(p: Vector2,b: Dictionary) -> Vector2:
	var d: Vector2 = p-b.center
	return Vector2(d.dot(b.x),d.dot(b.z))


func _world(p: Vector2,b: Dictionary) -> Vector2:
	return b.center+b.x*p.x+b.z*p.y


func overlaps(at: Vector3,radius: float) -> Array[String]:
	var result: Array[String] = []
	for b in boxes():
		var outside := (_local(Vector2(at.x,at.z),b).abs()-Vector2(b.half)).max(Vector2.ZERO)
		if outside.length()<radius-EPS: result.append(b.label)
	return result


# Slab intersection against a box expanded by the actor's radius. Expansion
# is intentionally conservative at corners, so even a dash cannot tunnel.
func _hit(p: Vector2,d: Vector2,b: Dictionary,r: float) -> Vector3:
	var q := _local(p,b)
	var v := Vector2(d.dot(b.x),d.dot(b.z))
	var h: Vector2 = b.half+Vector2.ONE*r
	var near := -INF
	var far := INF
	var normal := Vector2.ZERO
	for axis in 2:
		if absf(v[axis])<.000001:
			if absf(q[axis])>=h[axis]-EPS: return Vector3(2,0,0)
			continue
		var a := (-h[axis]-q[axis])/v[axis]
		var c := (h[axis]-q[axis])/v[axis]
		if minf(a,c)>near:
			near=minf(a,c)
			normal=Vector2.ZERO
			normal[axis]=-signf(v[axis])
		far=minf(far,maxf(a,c))
	if near>far or far<0.0 or near<-.00001 or near>1.0: return Vector3(2,0,0)
	var n: Vector2 = b.x*normal.x+b.z*normal.y
	return Vector3(maxf(near,0.0),n.x,n.y)


func _first_hit(p: Vector2,d: Vector2,r: float,geometry: Array[Dictionary]) -> Vector3:
	var hit := Vector3(2,0,0)
	for b in geometry:
		var next := _hit(p,d,b,r)
		if next.x<hit.x: hit=next
	return hit


func _depenetrate(p: Vector2,r: float,geometry: Array[Dictionary]) -> Vector2:
	# Door leaves may swing into a stationary body. Push out of the actual
	# transformed footprint before sweeping the next movement.
	for iteration in 12:
		var changed := false
		for b in geometry:
			var q := _local(p,b)
			var h: Vector2 = b.half+Vector2.ONE*r
			var gap := h-q.abs()
			if gap.x<=0 or gap.y<=0: continue
			var axis := 0 if gap.x<gap.y else 1
			q[axis]=(h[axis]+EPS)*(-1.0 if q[axis]<0 else 1.0)
			p=_world(q,b)
			changed=true
		if not changed: break
	return p


func resolve(from: Vector3,to: Vector3,radius: float) -> Vector3:
	var geometry := boxes()
	var p := _depenetrate(Vector2(from.x,from.z),radius,geometry)
	var d := Vector2(to.x-from.x,to.z-from.z)
	for iteration in 5:
		if d.length_squared()<.00000001: break
		var hit := _first_hit(p,d,radius,geometry)
		if hit.x>1.0:
			p+=d
			break
		var n := Vector2(hit.y,hit.z)
		p+=d*maxf(0.0,hit.x-EPS/maxf(d.length(),EPS))
		d=(d*(1.0-hit.x)).slide(n)
	return Vector3(p.x,to.y,p.y)


func _clear(p: Vector2,q: Vector2,r: float,geometry: Array[Dictionary]) -> bool:
	return _first_hit(p,q-p,r,geometry).x>1.0


func _grid_route(p: Vector2,q: Vector2,r: float,geometry: Array[Dictionary]) -> PackedVector2Array:
	var lo := Vector2i(((p.min(q)-Vector2.ONE*4.0)/CELL).floor())
	var hi := Vector2i(((p.max(q)+Vector2.ONE*4.0)/CELL).ceil())
	var grid := AStarGrid2D.new()
	grid.region=Rect2i(lo,hi-lo+Vector2i.ONE)
	grid.cell_size=Vector2.ONE*CELL
	grid.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			var at := Vector2(x,z)*CELL
			if at.x<-8.4 or at.x>50.0 or at.y>3.45 or at.y<-3.30-maxf(at.x-33.0,0.0)*.30:
				grid.set_point_solid(Vector2i(x,z))
	for b in geometry:
		var h: Vector2=b.half+Vector2.ONE*(r+EPS)
		var extent: Vector2=b.x.abs()*h.x+b.z.abs()*h.y
		var a := Vector2i(((b.center-extent)/CELL).floor()).max(lo)
		var c := Vector2i(((b.center+extent)/CELL).ceil()).min(hi)
		for x in range(a.x,c.x+1):
			for z in range(a.y,c.y+1):
				var at := Vector2(x,z)*CELL
				var d := _local(at,b).abs()
				if d.x<=h.x and d.y<=h.y: grid.set_point_solid(Vector2i(x,z))
	var endpoints: Array[Vector2i] = []
	for pos in [p,q]:
		var base := Vector2i((pos/CELL).round())
		var best := INF
		var selected := base
		for x in range(base.x-5,base.x+6):
			for z in range(base.y-5,base.y+6):
				var id := Vector2i(x,z)
				if not grid.region.has_point(id) or grid.is_point_solid(id): continue
				var at := Vector2(id)*CELL
				var dist: float = at.distance_squared_to(pos)
				if dist<best and (endpoints.size()>0 or _clear(p,at,r,geometry)):
					best=dist
					selected=id
		if best==INF: return PackedVector2Array()
		endpoints.append(selected)
	return grid.get_point_path(endpoints[0],endpoints[1])


# Path is used only when a direct leg is blocked. No teleport fallback:
# an unreachable companion waits until a route opens or the hero returns.
func direction(key: String,from: Vector3,to: Vector3,radius: float) -> Vector3:
	var p := Vector2(from.x,from.z)
	var q := Vector2(to.x,to.z)
	var geometry := boxes()
	if _clear(p,q,radius,geometry):
		routes.erase(key)
		return Vector3(q.x-p.x,0,q.y-p.y).normalized()
	var route: Dictionary = routes.get(key,{})
	var path: PackedVector2Array = route.get("path",PackedVector2Array())
	var goal: Vector2 = route.get("goal",Vector2(INF,INF))
	if goal.distance_to(q)>.65 or route.is_empty() or (path.is_empty() and int(route.get("retry",0))<=0):
		path=_grid_route(p,q,radius,geometry)
		routes[key]={"goal":q,"path":path,"retry":15}
	elif path.is_empty():
		route.retry=int(route.retry)-1
		return Vector3.ZERO
	for i in range(path.size()-1,-1,-1):
		if p.distance_to(path[i])>.10 and _clear(p,path[i],radius,geometry):
			var leg := (path[i]-p).normalized()
			return Vector3(leg.x,0,leg.y)
	routes[key]={"goal":q,"path":PackedVector2Array(),"retry":15}
	return Vector3.ZERO
