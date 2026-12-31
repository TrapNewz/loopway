// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package dns

import (
	"bytes"
	"encoding/binary"
	"strings"
)

const (
	headerSize   = 12
	isAnswer     = 0x80 // in the third byte
	truncated    = 0x02
	recursion    = 0x80 // in the fourth byte
	noError      = 0
	serverFailed = 2
)

// questionEnd is where the only question of a message ends, and its name.
func questionEnd(message []byte) (end int, name string, ok bool) {
	if len(message) < headerSize || binary.BigEndian.Uint16(message[4:]) != 1 {
		return 0, "", false
	}
	var labels []string
	place := headerSize
	for {
		if place >= len(message) {
			return 0, "", false
		}
		size := int(message[place])
		place++
		if size == 0 {
			break
		}
		// More would be a pointer. There is nothing before it to point at.
		if size > 63 || place+size > len(message) || place+size-headerSize > 255 {
			return 0, "", false
		}
		labels = append(labels, string(message[place:place+size]))
		place += size
	}
	// Type and class.
	if place += 4; place > len(message) {
		return 0, "", false
	}
	return place, strings.Join(labels, "."), true
}

func question(message []byte) (name string, ok bool) {
	_, name, ok = questionEnd(message)
	return name, ok && message[2]&isAnswer == 0
}

// fits says whether this answers that question.
func fits(answer, query []byte) bool {
	if len(answer) < headerSize || answer[0] != query[0] || answer[1] != query[1] || answer[2]&isAnswer == 0 {
		return false
	}
	end, _, ok := questionEnd(query)
	if !ok {
		return false
	}
	// Some servers leave the question out when they refuse.
	if binary.BigEndian.Uint16(answer[4:]) == 0 {
		return answer[3]&0x0f != noError
	}
	return len(answer) >= end && bytes.EqualFold(answer[headerSize:end], query[headerSize:end])
}

// reply is an answer without anything in it.
func reply(query []byte, code byte) []byte {
	end, _, ok := questionEnd(query)
	if !ok {
		return nil
	}
	answer := bytes.Clone(query[:end])
	// The kind of question and "please ask others" stay as they were.
	answer[2] = isAnswer | query[2]&0x79
	answer[3] = recursion | code
	clear(answer[6:headerSize])
	return answer
}
