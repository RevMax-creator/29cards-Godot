## Helpers for Android plugin singletons, whose signals outlive any transport.
class_name PluginSignals
extends RefCounted

## Disconnects every signal of `plugin` that calls into `target`.
static func disconnect_all(plugin: Object, target: Object) -> void:
	if plugin == null:
		return
	for sig in plugin.get_signal_list():
		var sig_name: String = str(sig["name"])
		for c in plugin.get_signal_connection_list(sig_name):
			var callable: Callable = c["callable"]
			if callable.get_object() == target:
				plugin.disconnect(sig_name, callable)
