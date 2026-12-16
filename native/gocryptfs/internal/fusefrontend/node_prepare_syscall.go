package fusefrontend

import (
	"path/filepath"
	"syscall"

	"libgocryptfs/v2/internal/syscallcompat"
)

func getParentPath(path string) string {
	parent := filepath.Dir(path)
	if parent == "." {
		return ""
	}
	return parent
}

// prepareAtSyscall returns a (dirfd, cName) pair that can be used
// with the "___at" family of system calls (openat, fstatat, unlinkat...) to
// access the backing encrypted child file.
func (rn *RootNode) prepareAtSyscall(path string) (dirfd int, cName string, err error) {
	if path == "/" {
		return rn.prepareAtSyscallMyself(path)
	}

	child := filepath.Base(path)
	parentPath := getParentPath(path)

	if parentPath == "/" && rn.isFiltered(child) {
		return -1, "", syscall.EPERM
	}

	var encryptName func(int, string, []byte) (string, error)
	if !rn.args.PlaintextNames {
		encryptName = func(dirfd int, child string, iv []byte) (cName string, err error) {
			// Badname allowed, try to determine filenames
			if rn.nameTransform.HaveBadnamePatterns() {
				return rn.nameTransform.EncryptAndHashBadName(child, iv, dirfd)
			}
			return rn.nameTransform.EncryptAndHashName(child, iv)
		}
	}

	// Cache lookup
	var iv []byte
	dirfd, iv = rn.dirCache.Lookup(parentPath)
	if dirfd > 0 {
		if rn.args.PlaintextNames {
			return dirfd, child, nil
		}
		var err error
		cName, err = encryptName(dirfd, child, iv)
		if err != nil {
			syscall.Close(dirfd)
			return -1, "", err
		}
		return dirfd, cName, nil
	}

	// Slowpath: Open ourselves & read diriv
	parentDirfd, myCName, errno := rn.prepareAtSyscallMyself(parentPath)
	if errno != nil {
		return
	}
	defer syscall.Close(parentDirfd)

	dirfd, err = syscallcompat.Openat(parentDirfd, myCName, syscall.O_NOFOLLOW|syscall.O_DIRECTORY|syscallcompat.O_PATH, 0)
	if err != nil {
		return -1, "", err
	}

	// Cache store
	if !rn.args.PlaintextNames {
		var err error
		iv, err = rn.nameTransform.ReadDirIVAt(dirfd)
		if err != nil {
			syscall.Close(dirfd)
			return -1, "", err
		}
	}
	rn.dirCache.Store(parentPath, dirfd, iv)

	if rn.args.PlaintextNames {
		return dirfd, child, nil
	}

	cName, err = encryptName(dirfd, child, iv)
	if err != nil {
		syscall.Close(dirfd)
		return -1, "", err
	}

	return
}

func (rn *RootNode) prepareAtSyscallMyself(path string) (dirfd int, cName string, err error) {
	dirfd = -1

	// Handle root node
	if path == "/" {
		var err error
		// Open cipherdir (following symlinks)
		dirfd, err = syscallcompat.Open(rn.args.Cipherdir, syscall.O_DIRECTORY|syscallcompat.O_PATH, 0)
		if err != nil {
			return -1, "", err
		}
		return dirfd, ".", nil
	}

	// Otherwise convert to prepareAtSyscall of parent node
	return rn.prepareAtSyscall(path)
}
