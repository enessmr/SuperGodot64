// Some packaged MinGW GCC builds advertise quick_exit functions missing from
// their bundled CRT headers. This compatibility include only affects those builds.
#include <bits/c++config.h>
#undef _GLIBCXX_HAVE_AT_QUICK_EXIT
#undef _GLIBCXX_HAVE_QUICK_EXIT
