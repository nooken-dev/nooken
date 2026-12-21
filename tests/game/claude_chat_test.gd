extends "res://qa/ui_test.gd"

func exercise():
    await boot()
    await preload("res://runtime/claude_chat_check.gd").new().run(game,check,keyboard.bind(KEY_F8),click,OUT)
    await done()
