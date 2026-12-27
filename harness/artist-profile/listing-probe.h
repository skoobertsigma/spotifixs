#include <dirent.h>

// Redirect calls only after Darwin has attached its Intel $INODE64 suffix to fdopendir.
DIR *profileListing(int fd);
#define fdopendir profileListing
