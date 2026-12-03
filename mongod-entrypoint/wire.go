package main

// A minimal MongoDB client: one OP_MSG command over TCP, with just enough BSON for the
// commands above and the server's replies.

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"math"
	"net"
	"time"
)

type elem struct {
	Key string
	Val any
}

type doc []elem

const opMsg = 2013

func command(addr string, cmd doc) error {
	conn, err := net.DialTimeout("tcp", addr, 5*time.Second)
	if err != nil {
		return err
	}
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(30 * time.Second))

	body, err := encode(cmd)
	if err != nil {
		return err
	}
	var msg bytes.Buffer
	binary.Write(&msg, binary.LittleEndian, []int32{int32(16 + 4 + 1 + len(body)), 1, 0, opMsg})
	binary.Write(&msg, binary.LittleEndian, uint32(0))
	msg.WriteByte(0)
	msg.Write(body)
	if _, err := conn.Write(msg.Bytes()); err != nil {
		return err
	}

	var hdr [16]byte
	if _, err := io.ReadFull(conn, hdr[:]); err != nil {
		return err
	}
	n := int32(binary.LittleEndian.Uint32(hdr[0:]))
	if op := binary.LittleEndian.Uint32(hdr[12:]); op != opMsg || n < 21 || n > 16<<20 {
		return fmt.Errorf("unexpected reply, opcode %d length %d", op, n)
	}
	rest := make([]byte, n-16)
	if _, err := io.ReadFull(conn, rest); err != nil {
		return err
	}
	if rest[4] != 0 {
		return errors.New("unexpected reply section")
	}
	reply, err := decode(rest[5:])
	if err != nil {
		return err
	}
	if ok, _ := reply["ok"].(float64); ok == 1 {
		return nil
	}
	return fmt.Errorf("%v (%v)", reply["errmsg"], reply["codeName"])
}

func encode(d doc) ([]byte, error) {
	var b bytes.Buffer
	b.Write([]byte{0, 0, 0, 0})
	for _, e := range d {
		if err := encodeElem(&b, e.Key, e.Val); err != nil {
			return nil, err
		}
	}
	b.WriteByte(0)
	out := b.Bytes()
	binary.LittleEndian.PutUint32(out, uint32(len(out)))
	return out, nil
}

func encodeElem(b *bytes.Buffer, key string, v any) error {
	name := append([]byte(key), 0)
	switch v := v.(type) {
	case string:
		b.WriteByte(0x02)
		b.Write(name)
		binary.Write(b, binary.LittleEndian, int32(len(v)+1))
		b.WriteString(v)
		b.WriteByte(0)
	case int32:
		b.WriteByte(0x10)
		b.Write(name)
		binary.Write(b, binary.LittleEndian, v)
	case doc:
		sub, err := encode(v)
		if err != nil {
			return err
		}
		b.WriteByte(0x03)
		b.Write(name)
		b.Write(sub)
	case []any:
		arr := doc{}
		for i, x := range v {
			arr = append(arr, elem{fmt.Sprint(i), x})
		}
		sub, err := encode(arr)
		if err != nil {
			return err
		}
		b.WriteByte(0x04)
		b.Write(name)
		b.Write(sub)
	default:
		return fmt.Errorf("cannot encode %T", v)
	}
	return nil
}

// decode reads a document's top level values. Nested documents are skipped.
func decode(b []byte) (map[string]any, error) {
	if len(b) < 5 || int(binary.LittleEndian.Uint32(b)) > len(b) {
		return nil, errors.New("short document")
	}
	b = b[4:binary.LittleEndian.Uint32(b)]
	out := map[string]any{}
	for len(b) > 1 {
		t := b[0]
		end := bytes.IndexByte(b[1:], 0)
		if end < 0 {
			return nil, errors.New("bad key")
		}
		key := string(b[1 : 1+end])
		b = b[2+end:]
		size := 0
		switch t {
		case 0x01, 0x09, 0x11, 0x12:
			size = 8
			if t == 0x01 && len(b) >= 8 {
				out[key] = math.Float64frombits(binary.LittleEndian.Uint64(b))
			}
		case 0x02:
			if len(b) < 4 {
				return nil, errors.New("short string")
			}
			size = 4 + int(binary.LittleEndian.Uint32(b))
			if size <= len(b) && size > 4 {
				out[key] = string(b[4 : size-1])
			}
		case 0x03, 0x04:
			if len(b) < 4 {
				return nil, errors.New("short document")
			}
			size = int(binary.LittleEndian.Uint32(b))
		case 0x05:
			if len(b) < 4 {
				return nil, errors.New("short binary")
			}
			size = 5 + int(binary.LittleEndian.Uint32(b))
		case 0x07:
			size = 12
		case 0x08:
			size = 1
		case 0x0A:
		case 0x10:
			size = 4
			if len(b) >= 4 {
				out[key] = int32(binary.LittleEndian.Uint32(b))
			}
		default:
			return out, nil
		}
		if size > len(b) {
			return nil, errors.New("truncated document")
		}
		b = b[size:]
	}
	return out, nil
}
