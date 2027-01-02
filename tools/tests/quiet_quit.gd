## Ends a scene test without Godot's "ObjectDB instances were leaked" and "resources still in
## use" at exit, so that a real leak stands out (OIN-126):
##   QuietQuit.quit(get_tree(), 1 if failures.size() > 0 else 0)
##
## Godot prints both when it quits while a sound is playing, and the music plays in every test
## that opens the title or the office. They are harmless: the sounds are the engine's own,
## still held by the audio server, and the process is ending. The game itself doesn't wait,
## so closing its window while the music plays still prints them.
##
## stop() only asks. The audio thread lets go at its next mix and the main thread frees the
## sound on a frame after that. The headless driver mixes about every 93 ms, so a fixed number
## of frames is a guess. This waits for the sounds themselves.
class_name QuietQuit

const MAX_WAIT_MS := 2000  # about 20 mixes; after that, quit and let Godot report the leak


static func quit(tree: SceneTree, exit_code: int) -> void:
	var held: Array[WeakRef] = []
	var deadline := Time.get_ticks_msec() + MAX_WAIT_MS
	while true:
		# Every frame, because a timer or a button can start another sound while this waits.
		for p: AudioStreamPlayer in tree.root.find_children("*", "AudioStreamPlayer", true, false):
			if p.playing:
				held.append(weakref(p.get_stream_playback()))
				p.stop()
		held = held.filter(func(r: WeakRef) -> bool: return r.get_ref() != null)
		if held.is_empty() or Time.get_ticks_msec() > deadline:
			break
		await tree.process_frame
	tree.quit(exit_code)
