/* C99 check: must not include C++ headers */
#if defined(__cplusplus)
#error "compile this file as C"
#endif
/* Compiled as C99: proves btp_dsp.h has no C++ in it and the symbols link. */
#include "btp_dsp.h"
#include <string.h>

int btp_c_header_check(void)
{
    char        name[32];
    btp_engine* e = btp_engine_create(48000.f, 1024);
    if(!e)
        return 1;
    if(btp_engine_load_builtin(e, 0, 1) != BTP_OK)
        return 2;
    if(btp_engine_param_count(e, 0) != 4)
        return 3;
    if(btp_engine_param_name(e, 0, 0, name, sizeof name) < 0 || strcmp(name, "Time") != 0)
        return 4;
    btp_engine_destroy(e);
    return strlen(btp_dsp_version()) > 0 ? 0 : 5;
}
