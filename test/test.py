import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer

def word(op, n=0, f=0, p=0, aux=0, action=0):
    return (op<<28)|(p<<25)|(aux<<22)|(action<<20)|(f<<16)|n

END = word(15)

async def tick(d, count=1):
    await ClockCycles(d.clk, count)
    await Timer(1, unit="ns")

async def init(d):
    for s in ("start","start_b","instr_we","write_b","instr_data","instr_addr",
              "loop_start","loop_end","loop_count","gpio_in","tx_data","rst_n"):
        getattr(d,s).value = 0
    cocotb.start_soon(Clock(d.clk, 10, unit="ns").start())
    await tick(d,2)
    d.rst_n.value = 1
    await tick(d,4)

async def load(d, words, b=False):
    we = d.write_b if b else d.instr_we
    we.value = 1
    for addr, value in enumerate(words):
        d.instr_addr.value = addr
        d.instr_data.value = value
        await tick(d)
    we.value = 0

async def start(d, b=False):
    s = d.start_b if b else d.start
    s.value = 1
    await tick(d)
    s.value = 0

@cocotb.test()
async def uart(d):
    await init(d)
    for n, data in [(5000,65),(8,0),(8,255),(16,0x96)]:
        await load(d,[word(1,n),word(4,n),word(1,n,1),END])
        await load(d,[word(6,100),word(8,n//2,2),word(5,n),word(8,n,3),END],True)
        d.loop_start.value = d.loop_end.value = 1
        d.loop_count.value = 8
        d.tx_data.value = data
        await start(d,True)
        await start(d)
        await tick(d,10*n)
        assert d.busy.value == 1 and d.gpio_out.value == 1
        await tick(d)
        assert d.done.value == 1 and d.error.value == 0
        assert d.done_b.value == 1 and d.error_b.value == 0
        assert int(d.received.value) == data<<24

@cocotb.test()
async def output_loop(d):
    await init(d)
    await load(d,[word(1,2,1),word(10,1,aux=1,action=2),word(0,1,aux=1,action=1),word(2,1),END])
    d.loop_start.value = 1
    d.loop_end.value = 2
    d.loop_count.value = 2
    await start(d)
    d.loop_end.value = 0
    d.instr_we.value = 1
    d.instr_addr.value = 1
    d.instr_data.value = END
    for expected in [1,1,2,0,3,1,1]:
        await tick(d)
        assert int(d.gpio_out.value) == expected
    assert d.gpio_oe.value == 2
    await tick(d)
    assert d.done.value == 1

@cocotb.test()
async def events(d):
    await init(d)
    await load(d,[word(7,20,1),word(3,1),word(6,20),word(8,1,2),END])
    await start(d)
    await tick(d,4)
    d.gpio_in.value = 1
    await tick(d,6)
    assert d.sample_reg.value == 1
    d.gpio_in.value = 0
    await tick(d,6)
    assert d.done.value == 1 and d.error.value == 0
    await load(d,[word(7,3,1),END])
    await start(d)
    await tick(d,2)
    assert d.busy.value == 1
    await tick(d)
    assert d.error.value == 1 and d.busy.value == 0

@cocotb.test()
async def pulse_branch(d):
    await init(d)
    for width in [1,4,5,9]:
        await load(d,[word(9,30,1),word(12,5),word(13,f=12),word(1,1,0),END])
        await start(d)
        await tick(d,2)
        d.gpio_in.value = 1
        await tick(d,width)
        d.gpio_in.value = 0
        await tick(d,9)
        assert int(d.measure_reg.value) == width
        assert d.done.value == 1 and d.error.value == 0
        assert int(d.gpio_oe.value) == int(width<5)
        d.rst_n.value = 0
        await tick(d)
        d.rst_n.value = 1
        await tick(d,4)

@cocotb.test()
async def barrier(d):
    await init(d)
    await load(d,[word(11,20),END])
    await load(d,[word(11,20),END],True)
    await start(d)
    await tick(d,5)
    assert d.sync_ready.value == 1
    await start(d,True)
    await tick(d,2)
    assert d.done.value == d.done_b.value == 1
    assert d.error.value == d.error_b.value == 0

@cocotb.test()
async def faults(d):
    await init(d)
    await start(d)
    assert d.error.value == 1
    for bad in [word(14),word(1,0),word(1,1,action=1),word(8,1,3),word(11,2)]:
        await load(d,[word(1,1,1),bad,END])
        await start(d)
        await tick(d,4)
        assert d.error.value == 1 and d.gpio_oe.value == 0 and d.done.value == 0
    await load(d,[word(0,1)]*8)
    await start(d)
    await tick(d,8)
    assert d.error.value == 1 and d.busy.value == 0
