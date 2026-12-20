#define RVMODEL_BOOT
#define RVMODEL_HALT \
    la t0, tohost; \
    li t1, 1; \
    sw t1, 0(t0); \
    1: j 1b;
#define RVMODEL_DATA_BEGIN \
    .pushsection .tohost,"aw",@progbits; \
    .balign 64; .global tohost; tohost: .dword 0; \
    .balign 64; .global fromhost; fromhost: .dword 0; \
    .popsection; \
    .balign 4; .global begin_signature; begin_signature:
#define RVMODEL_DATA_END \
    .balign 4; .global end_signature; end_signature:
#define RVMODEL_IO_INIT
#define RVMODEL_IO_WRITE_STR(_R, _STR)
#define RVMODEL_IO_CHECK()
#define RVMODEL_IO_ASSERT_GPR_EQ(_S, _R, _V)
#define RVMODEL_SET_MSW_INT
#define RVMODEL_CLEAR_MSW_INT
#define RVMODEL_CLEAR_MTIMER_INT
#define RVMODEL_CLEAR_MEXT_INT
