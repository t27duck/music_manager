"""A tiny GTK window that offers one file as a drag source (text/uri-list), so xdotool can
perform a real XDND drag-and-drop into the app. Usage: python3 dragsrc.py /path/to/file"""

import sys

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

uri = GLib.filename_to_uri(sys.argv[1], None)

win = Gtk.Window(title="dragsrc")
win.set_decorated(False)
win.move(0, 0)
win.set_keep_above(True)
box = Gtk.EventBox()
box.add(Gtk.Label(label="drag me"))
box.set_size_request(120, 120)
box.drag_source_set(Gdk.ModifierType.BUTTON1_MASK, [], Gdk.DragAction.COPY)
box.drag_source_add_uri_targets()
box.connect("drag-data-get", lambda _w, _ctx, data, _info, _time: data.set_uris([uri]))
win.add(box)
win.connect("destroy", Gtk.main_quit)
win.show_all()
Gtk.main()
