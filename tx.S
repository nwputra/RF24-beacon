#include	"attiny13.inc"

; R16 = gen purpose
; R17 = wdtcnt
; R18 = msgcnt
; R19 = Delay
; R20 = Delay Counter
; R21 = Delay Counter
; R22 = Element Delay Count
; R23 = Next Element Delay Count
;
#define		cmd			R16
#define		val			R17
#define		cnt			R18
#define		delay			R19
#define		_di			R20
#define		_dj			R21
#define		elcnt			R22
#define		nxcnt			R23


		.equ	FCPU,		4800000

		.equ	CE,		4
		.equ	CS,		3
		.equ    SCK,		2
		.equ    MISO,		1
		.equ    MOSI,		0


		.equ	CONFREG,	0x00
		.equ	ENAAREG,	0x01
		.equ	ENRXREG,	0x02
		.equ	AWREG,		0x03
		.equ	RETREG,		0x04
		.equ	RFCHREG,	0x05
		.equ	RFSREG,		0x06
		.equ	STATREG,	0x07
		.equ	OTXREG,		0x08
		.equ	RPDREG,		0x09
		.equ	RXADDR,		0x0A
		.equ	TXADDR,		0x10


		.org	0x0000
		.global	init
init:		rjmp	Reset

		.org	0x0002
		rjmp	Reset

		.org	0x0010
		rjmp	Reset

;
; Subroutine for delay 10uS at 4.8 MHz 
; 1 instruction cycle = 1/4.8 uS
; To get 10uS, need to spent 48 instruction cycle
; User set R19 as how many mS is requested
;
; Input			: delay = 10 micro Seconds delay
; Registers Used 	: delay, _di
Delay10uS:
		ldi	_di,(FCPU/400000)				; 1

DL_1:		dec	_di						; 1
		nop							; 1
		brne	DL_1						; 2/1
									; 12*4 + 1 = 49 cycle

		dec	delay						; Loop as requested by user
		brne	Delay10uS
		ret


;
; Subroutine for delay 1mS at 4.8 MHz
; 1 instruction cycle = 1/4.8 uS
; To get 1mS, need to spent 4800 instruction cycle
;
; Input			: delay = mili Seconds delay
; Registers Used 	: delay, _di, _dj
;
DelayMS:
		ldi	_di,(FCPU/800000)				; 1
DLM1:		ldi	_dj,200						; 1

DLM2:		dec	_dj						; 1
		nop							; 1
		brne	DLM2						; 2/1
									; 200*4 + 1 = 801 cycle
		dec	_di						; 1
		brne	DLM1						; 6*801 + 1 = 4801 cycle

		dec	delay						; Loop as requested by user
		wdr							; sanity OK
		brne	DelayMS
		ret


;
; Subroutine for sending and reading to simulate SPI
; hardware
;
; Input			: r0 = data to be sent
;
; Registers Used	: no 
;
; Return value		: r0 = data received from Slave
;
wrspi:		push	cnt						;
		ldi	cnt,8						; 8 bit of data transfer
		cbi	PORTB,SCK					; SCK must low

SP_1:		sbrc	r0, 7						; Check MSB to be sent
		sbi	PORTB,MOSI					; skipped if 0
		sbrs	r0, 7						; 
		cbi	PORTB,MOSI					; skipped if 1

		lsl	r0						; Get LSB from MISO
		sbic	PINB,MISO					; 
		inc	r0						; skipped if 0, otherwise LSB set to 1
		sbi	PORTB,SCK					; A positive pulse to SCLK
		nop
		cbi	PORTB,SCK					;
		dec	cnt						; Repeat 8 times
		brne	SP_1						;
		pop	cnt
		ret


;
; Subroutine for writing a byte to RF24's register
;
; Input			: cmd = register address
;			: val = data to be written
;
;
wReg:		cbi	PORTB,CS					; Chip Select 
		ori	cmd,(1<<5)					; Write Reg Command
		mov	r0,cmd						; Send register address
		rcall	wrspi
		mov	r0,val						; Send the value
		rcall	wrspi
		sbi	PORTB,CS					; Release Chip Select
		ret


;
; Subroutine for getting Status of RF24
;
; Input			: Nothing
; Returns		: r0 = Status
;
;
gStat:		cbi	PORTB,CS					; Chip Select 
		eor	r0,r0
		com	r0						; R0 = 0xFF
		rcall	wrspi						; R0 now contains status
		sbi	PORTB,CS					; Release Chip Select
		ret



; Reset goes here ...
; - Setup hardware IO PORT
; - Send one flash on HBEAT LED
; - Check whether WDT triggered this reset
;
;
Reset:		ldi	r28,lo8( RAMEND )				; Top of RAM
		out	SPL,r28						; Initialize Stack Pointer

		ldi	val,((1<<MISO)|(1<<CS))				; Set PullUps for inputs
		out	PORTB,val					; CS is active low, turn it OFF
		ldi	val,0x1D					; PORTB Bit as output, except PB1 (MISO)
		out	DDRB,val

Main:		ldi	delay,5						; delay 5 mS to allow RF24 to settle
		rcall	DelayMS

		eor	val,val
		out	MCUSR,val					; clear all MCUSR

		ldi	cmd,CONFREG					; 0:RX_DR:TX_DS:MX_RT CRC:CLEN:PWRUP:RX
		ldi	val,0x0C					; 0E = No interrupts, CRC enabled, 2 CRC Byte, PWRUP, RX=0 (TX MODE)
		rcall	wReg

		ldi	cmd,ENAAREG					; Enable Auto ACK on Pipe 0 only 
		ldi	val,0x01					; 
		rcall	wReg

		ldi	cmd,ENRXREG					; Enable RX Pipe 0 only
		ldi	val,0x01					; 
		rcall	wReg

		ldi	cmd,AWREG					; Set Address 5 bytes
		ldi	val,0x03					; 
		rcall	wReg

		ldi	cmd,RETREG					; Retry Parameter
		ldi	val,0xFF					; 15 times with 4mS interval
		rcall	wReg

		ldi	cmd,RFCHREG					; Channel 2
		ldi	val,0x02					; 
		rcall	wReg

		ldi	cmd,RFSREG					; RF SETUP : 1 Mbps, -12dBm
		ldi	val,0x03					; 
		rcall	wReg

		cbi	PORTB,CS					; Send Address (5 bytes)
		ldi	val,0xE7					; Address is 0xE7E7E7E7E7
		mov	r0,val
		rcall	wrspi
		mov	r0,val
		rcall	wrspi
		mov	r0,val
		rcall	wrspi
		mov	r0,val
		rcall	wrspi
		mov	r0,val
		rcall	wrspi
		sbi	PORTB,CS					; Release CS

		ldi	cmd,STATREG					; Clear Status flags
		ldi	val,0x70					; 
		rcall	wReg

		ldi	cmd,CONFREG					; Power Up
		ldi	val,0x0E					; 
		rcall	wReg

		sbi	PORTB,CE					; Enable TRX (CE=1)
		cli							; no interrupts

		eor	cnt,cnt						; Clear counter

Loop:		inc	cnt						; Next value
		cpi	cnt,10						; < 10 ?
		brlo	Cont						; Yes, skip resetting the cnt
		eor	cnt,cnt						; cnt = 0
			
Cont:		cbi	PORTB,CS					;
		ldi	val,0xE1					; Flush TX Command
		mov	r0,val						;
		rcall	wrspi
		sbi	PORTB,CS					; Release CS

		ldi	r31,hi8( msgstr )				; Pointer to message to be sent
		ldi	r30,lo8( msgstr )				;
		ldi	elcnt,7

		cbi	PORTB,CS					; Begin sequence
		ldi	val,0xA0					; Write payload
		mov	r0,val						;
		rcall	wrspi

MsgLoop:	or	elcnt,elcnt					; Check message count
		breq	MsgEnd

		lpm	r0,Z+						; Load message to R0
		rcall	wrspi

		dec	elcnt						; loop until all sent
		rjmp	MsgLoop

MsgEnd:		mov	r0,cnt						; Suffix value
		ldi	val,'0'						; convert to 0-9
		or	r0,val
		rcall	wrspi
		sbi	PORTB,CS					; Release CS


WaitTX:		rcall	gStat						; Get Status
		ldi	val,0x31					; Check TX FULL, MAX_RT and TX_DS
		and	r0,val						;
		breq	WaitTX

		sbrs	r0,4						; MAX_RT
		ldi	delay,250					; Wait 250 mS when not MAX_RT
		sbrc	r0,4						; 
		ldi	delay,125					; Wait 125 mS otherwise
		
		ldi	cmd,STATREG					; Clear Status flags
		ldi	val,0x70					; 
		rcall	wReg

		rcall	DelayMS
		
		rjmp	Loop						; loop forever

msgstr: 	.byte			'Y', 'B', '1', 'N', 'W', 'P', '/' 





