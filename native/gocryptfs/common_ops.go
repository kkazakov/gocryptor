package main

import (
	"C"
)

//export gcf_get_attrs
func gcf_get_attrs(sessionID int, relPath string) (uint32, uint64, uint64, bool) {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return 0, 0, 0, false
	}
	volume := value.(*Volume)
	st, err := volume.rootNode.Lookup(relPath)
	if err != nil {
		return 0, 0, 0, false
	}
	return st.Mode, uint64(st.Size), uint64(st.Mtim.Sec), true
}

//export gcf_rename
func gcf_rename(sessionID int, oldPath string, newPath string) bool {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return false
	}
	volume := value.(*Volume)
	return volume.rootNode.Rename(oldPath, newPath) == nil
}
