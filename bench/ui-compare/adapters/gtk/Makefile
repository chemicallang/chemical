CC ?= cc
PKG_CONFIG ?= pkg-config
BUILD ?= build
TARGET := $(BUILD)/ui_compare_gtk
CFLAGS ?= -O2 -std=c11
CFLAGS += -Wall -Wextra
GTK_CFLAGS := $(shell $(PKG_CONFIG) --cflags gtk+-3.0)
GTK_LIBS := $(shell $(PKG_CONFIG) --libs gtk+-3.0)

.PHONY: all clean
all: $(TARGET)

$(TARGET): main.c
	mkdir -p $(BUILD)
	$(CC) $(CFLAGS) $(GTK_CFLAGS) -o $@ $< $(GTK_LIBS)

clean:
	rm -f $(TARGET)
