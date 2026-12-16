package main

import (
	"C"
	"strings"
	"unsafe"

	"libgocryptfs/v2/allocator"
)

//export gcf_list_dir
func gcf_list_dir(sessionID int, dirName string) (*C.char, *C.int, C.int) {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return nil, nil, 0
	}
	volume := value.(*Volume)
	directory, err := volume.rootNode.OpendirHandle(dirName)
	if err != nil {
		return nil, nil, 0
	}
	defer directory.Release()
	var plain strings.Builder
	var modes []uint32
	for {
		entry := directory.Readdirent()
		if entry == nil {
			break
		}
		plain.WriteString(entry.Name)
		plain.WriteString("\x00")
		modes = append(modes, entry.Mode)
	}
	p := allocator.Malloc(len(modes))
	for i := 0; i < len(modes); i++ {
		offset := C.sizeof_int * uintptr(i)
		*(*C.int)(unsafe.Pointer(uintptr(p) + offset)) = (C.int)(modes[i])
	}
	return C.CString(plain.String()), (*C.int)(p), (C.int)(len(modes))
}

//export gcf_mkdir
func gcf_mkdir(sessionID int, path string, mode uint32) bool {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return false
	}
	volume := value.(*Volume)
	return volume.rootNode.Mkdir(path, mode) == nil
}

//export gcf_rmdir
func gcf_rmdir(sessionID int, relPath string) bool {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return false
	}
	volume := value.(*Volume)
	return volume.rootNode.Rmdir(relPath) == nil
}
