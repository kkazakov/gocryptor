package main

import (
	"C"

	"libgocryptfs/v2/internal/contentenc"
	"libgocryptfs/v2/internal/fusefrontend"
)

func (volume *Volume) registerFileHandle(fh *fusefrontend.File) int {
	volume.handlesLock.Lock()
	c := 0
	for {
		_, ok := volume.fileHandles[c]
		if !ok {
			break
		}
		c++
	}
	volume.fileHandles[c] = fh
	volume.handlesLock.Unlock()
	return c
}

//export gcf_open
func gcf_open(sessionID int, path string, flags uint32) int {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return -1
	}
	volume := value.(*Volume)
	fh, err := volume.rootNode.Open(path, flags)
	if err != nil {
		return -1
	}
	return volume.registerFileHandle(fh)
}

//export gcf_create
func gcf_create(sessionID int, path string, flags uint32, mode uint32) int {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return -1
	}
	volume := value.(*Volume)
	fh, err := volume.rootNode.Create(path, flags, mode)
	if err != nil {
		return -1
	}
	return volume.registerFileHandle(fh)
}

//export gcf_truncate
func gcf_truncate(sessionID int, handleID int, offset uint64) bool {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return false
	}
	volume := value.(*Volume)

	volume.handlesLock.RLock()
	f := volume.fileHandles[handleID]
	volume.handlesLock.RUnlock()

	return f.Truncate(offset) == nil
}

//export gcf_read_file
func gcf_read_file(sessionID, handleID int, offset uint64, dst_buff []byte) uint32 {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return 0
	}
	volume := value.(*Volume)

	volume.handlesLock.RLock()
	f := volume.fileHandles[handleID]
	volume.handlesLock.RUnlock()

	out, err := f.Read(dst_buff, offset)

	if err != nil {
		return 0
	} else {
		return uint32(len(out))
	}
}

//export gcf_write_file
func gcf_write_file(sessionID, handleID int, offset uint64, data []byte) uint32 {
	length := len(data)
	if length > contentenc.MAX_KERNEL_WRITE {
		// This would crash us due to our fixed-size buffer pool
		return 0
	}

	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return 0
	}
	volume := value.(*Volume)

	volume.handlesLock.RLock()
	f := volume.fileHandles[handleID]
	volume.handlesLock.RUnlock()

	n, _ := f.Write(data, int64(offset))
	return n
}

//export gcf_close_file
func gcf_close_file(sessionID, handleID int) {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return
	}
	volume := value.(*Volume)
	volume.handlesLock.Lock()
	volume.fileHandles[handleID].Release()
	delete(volume.fileHandles, handleID)
	volume.handlesLock.Unlock()
}

//export gcf_remove_file
func gcf_remove_file(sessionID int, path string) bool {
	value, ok := OpenedVolumes.Load(sessionID)
	if !ok {
		return false
	}
	volume := value.(*Volume)
	return volume.rootNode.Unlink(path) == nil
}
