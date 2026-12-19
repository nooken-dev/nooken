extends RefCounted
## A stream, active stepper and arch can each be heard from a different side.
## The broad wind/ocean bed, UI, music and native media bypass these effects.
const LABELS=["Water","Workshop","Garden"]
var buses:Array[StringName]=[]
var effects:Array[AudioEffectPanner]=[]
var target:=Vector3.ZERO
var pan:=Vector3.ZERO
var enabled:=true
var response_rate:=10.

func connect_sources(players:Array):
    for i in players.size():
        var slot=AudioServer.bus_count
        AudioServer.add_bus()
        if AudioServer.bus_count<=slot:break
        var bus=StringName("Island "+LABELS[i]+" "+str(get_instance_id()))
        AudioServer.set_bus_name(slot,bus)
        var effect:=AudioEffectPanner.new()
        AudioServer.add_bus_effect(slot,effect)
        players[i].bus=bus
        effects.append(effect)
        buses.append(bus)

func blend(dt:float):
    var aim:=target if enabled else Vector3.ZERO
    if aim==pan:return
    pan=pan.lerp(aim,1.-exp(-response_rate*dt))
    if pan.distance_squared_to(aim)<.0000001:pan=aim
    for i in effects.size():effects[i].pan=pan[i]

func close():
    for name in buses:
        var i:=AudioServer.get_bus_index(name)
        if i>0:AudioServer.remove_bus(i)
    buses.clear()
    effects.clear()

