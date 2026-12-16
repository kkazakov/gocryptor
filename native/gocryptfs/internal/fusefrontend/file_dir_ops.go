package fusefrontend

import (
	"syscall"

	"libgocryptfs/v2/internal/configfile"
	"libgocryptfs/v2/internal/nametransform"
	"libgocryptfs/v2/internal/syscallcompat"
)

func (rn *RootNode) OpendirHandle(path string) (file *File, err error) {
	var fd int = -1
	var dirIV []byte

	dirfd, cName, err := rn.prepareAtSyscallMyself(path)
	if err != nil {
		return
	}
	defer syscall.Close(dirfd)

	// Open backing directory
	fd, err = syscallcompat.Openat(dirfd, cName, syscall.O_RDONLY|syscall.O_DIRECTORY|syscall.O_NOFOLLOW, 0)
	if err != nil {
		return
	}

	entries, err := syscallcompat.Getdents(fd)
	if err != nil {
		goto err_out
	}

	if !rn.args.PlaintextNames {
		// Read the DirIV from disk
		dirIV, err = rn.nameTransform.ReadDirIVAt(fd)
		if err != nil {
			syscall.Close(fd)
			goto err_out
		}
	}

	file, err = NewFile(path, fd, cName, rn)
	if err != nil {
		goto err_out
	}

	file.dirHandle = &DirHandle{
		entries:   entries,
		dirIV:     dirIV,
		isRootDir: path == "/",
	}

	return file, err

err_out:
	if fd >= 0 {
		syscall.Close(fd)
	}
	return
}

type DirHandle struct {
	// Content of gocryptfs.diriv. nil if plaintextnames is used.
	dirIV []byte

	isRootDir bool

	entries []syscallcompat.DirEntry
}

// This function is symlink-safe through use of openBackingDir() and
// ReadDirIVAt().
func (f *File) Readdirent() (entry *syscallcompat.DirEntry) {
	f.fdLock.RLock()
	defer f.fdLock.RUnlock()

	for {
		if len(f.dirHandle.entries) == 0 {
			return nil
		}
		entry = &f.dirHandle.entries[0]
		f.dirHandle.entries = f.dirHandle.entries[1:]

		cName := entry.Name
		if cName == "." || cName == ".." {
			// We want these as-is
			return
		}
		if f.dirHandle.isRootDir && cName == configfile.ConfDefaultName {
			// silently ignore "gocryptfs.conf" in the top level dir
			continue
		}
		if f.rootNode.args.PlaintextNames {
			return
		}
		if !f.rootNode.args.DeterministicNames && cName == nametransform.DirIVFilename {
			// silently ignore "gocryptfs.diriv" everywhere if dirIV is enabled
			continue
		}
		// Handle long file name
		isLong := nametransform.LongNameNone
		if f.rootNode.args.LongNames {
			isLong = nametransform.NameType(cName)
		}
		if isLong == nametransform.LongNameContent {
			cNameLong, err := nametransform.ReadLongNameAt(f.intFd(), cName)
			if err != nil {
				continue
			}
			cName = cNameLong
		} else if isLong == nametransform.LongNameFilename {
			// ignore "gocryptfs.longname.*.name"
			continue
		}
		name, err := f.rootNode.nameTransform.DecryptName(cName, f.dirHandle.dirIV)
		if err != nil {
			continue
		}
		// Override the ciphertext name with the plaintext name but reuse the rest
		// of the structure
		entry.Name = name
		return
	}
}
