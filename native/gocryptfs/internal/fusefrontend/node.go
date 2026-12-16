package fusefrontend

import (
	"syscall"

	"golang.org/x/sys/unix"

	"libgocryptfs/v2/internal/nametransform"
	"libgocryptfs/v2/internal/syscallcompat"
)

// Lookup - FUSE call for discovering a file.
func (rn *RootNode) Lookup(name string) (*syscall.Stat_t, error) {
	dirfd, cName, err := rn.prepareAtSyscall(name)
	if err != nil {
		return nil, err
	}
	defer syscall.Close(dirfd)

	// Get device number and inode number into `st`
	st, err := syscallcompat.Fstatat2(dirfd, cName, unix.AT_SYMLINK_NOFOLLOW)
	if err != nil {
		return nil, err
	}

	// Translate ciphertext size in `st.Attr.Size` to plaintext size
	rn.translateSize(dirfd, cName, st)

	return st, nil
}

// Unlink - FUSE call. Delete a file.
//
// Symlink-safe through use of Unlinkat().
func (rn *RootNode) Unlink(name string) (err error) {
	dirfd, cName, err := rn.prepareAtSyscall(name)
	if err != nil {
		return
	}
	defer syscall.Close(dirfd)

	// Delete content
	err = syscallcompat.Unlinkat(dirfd, cName, 0)
	if err != nil {
		return err
	}
	// Delete ".name" file
	if !rn.args.PlaintextNames && nametransform.IsLongContent(cName) {
		err = nametransform.DeleteLongNameAt(dirfd, cName)
	}
	return err
}

// Rename - FUSE call.
// This function is called on the PARENT DIRECTORY of `name`.
//
// Symlink-safe through Renameat().
//
// libgocryptfs: using Renameat instead of Renameat2 to support older kernels
func (rn *RootNode) Rename(name string, newName string) (err error) {
	dirfd, cName, err := rn.prepareAtSyscall(name)
	if err != nil {
		return
	}
	defer syscall.Close(dirfd)

	dirfd2, cName2, err := rn.prepareAtSyscall(newName)
	if err != nil {
		return
	}
	defer syscall.Close(dirfd2)
	defer func() {
		if err == nil {
			rn.dirCache.Delete(name)
			rn.dirCache.Delete(newName)
		}
	}()

	// Easy case.
	if rn.args.PlaintextNames {
		err = syscallcompat.Renameat(dirfd, cName, dirfd2, cName2)
		return
	}
	// Long destination file name: create .name file
	nameFileAlreadyThere := false
	if nametransform.IsLongContent(cName2) {
		err = rn.nameTransform.WriteLongNameAt(dirfd2, cName2, newName)
		// Failure to write the .name file is expected when the target path already
		// exists. Since hashes are pretty unique, there is no need to modify the
		// .name file in this case, and we ignore the error.
		if err == syscall.EEXIST {
			nameFileAlreadyThere = true
		} else if err != nil {
			return err
		}
	}
	// Actual rename
	err = syscallcompat.Renameat(dirfd, cName, dirfd2, cName2)
	if err == syscall.ENOTEMPTY || err == syscall.EEXIST {
		// If an empty directory is overwritten we will always get an error as
		// the "empty" directory will still contain gocryptfs.diriv.
		// Interestingly, ext4 returns ENOTEMPTY while xfs returns EEXIST.
		// We handle that by trying to fs.Rmdir() the target directory and trying
		// again.
		if rn.Rmdir(newName) == nil {
			err = syscallcompat.Renameat(dirfd, cName, dirfd2, cName2)
		}
	}
	if err != nil {
		if nametransform.IsLongContent(cName2) && !nameFileAlreadyThere {
			// Roll back .name creation unless the .name file was already there
			nametransform.DeleteLongNameAt(dirfd2, cName2)
		}
		return err
	}
	if nametransform.IsLongContent(cName) {
		nametransform.DeleteLongNameAt(dirfd, cName)
	}
	return nil
}
