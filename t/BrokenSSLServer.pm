package BrokenSSLServer;

# A local TLS server for t/195_ssl_timeout.t, which handles one request and
# misbehaves. Run it in a process of its own with run_server($behavior), which
# prints the server's port first. $behavior is one of:
#
#   never_answer         reads the request, but doesn't answer
#   send_partial_record  stops in the middle of a TLS record of the response
#   never_read           doesn't read the request
#   reset                resets the connection after a complete response
#
# The server exits when it gets a second connection, or after a few seconds.

use strict;
use warnings;

use Exporter 'import';
use IO::Select;
use IO::Socket::INET;
use IO::Socket::SSL;
use IO::Socket::SSL::Utils;
use Socket qw( SOL_SOCKET SO_LINGER );

our @EXPORT = "run_server";

sub run_server {
    my ($behavior) = @_;

    my ( $cert, $key ) = CERT_create();
    my $listener = IO::Socket::INET->new( Listen => 2, LocalAddr => "127.0.0.1" )
      or die "Could not listen: $@";
    $| = 1;
    print $listener->sockport, "\n";

    my $client = $listener->accept
      or die "Could not accept: $!";
    IO::Socket::SSL->start_SSL  #
        ( $client, SSL_server => 1, SSL_cert => $cert, SSL_key => $key )
         or die "TLS handshake failed: " . IO::Socket::SSL->errstr;

    return wait_for_exit($listener)
        if $behavior eq "never_read";

    # wait for the whole request, and discard it
    do { local $/ = "\x0D\x0A\x0D\x0A"; readline $client };

    my $headers = "HTTP/1.1 200 OK\x0D\x0AContent-Length: 1000\x0D\x0A\x0D\x0A";
    if ( $behavior eq "send_partial_record" ) {
        syswrite $client, $headers . "x" x 100;
        $client->stop_SSL( SSL_no_shutdown => 1 );
        # The header of a TLS record that announces 16 KiB of data.
        syswrite $client, "\x17\x03\x03\x40\x00";
    }
    elsif ( $behavior eq "reset" ) {
        syswrite $client, $headers . "x" x 1000;
        # let the client read the response first, because a reset discards unread data
        sleep 1;
        setsockopt $client, SOL_SOCKET, SO_LINGER, pack "ii", 1, 0;
        $client->stop_SSL( SSL_no_shutdown => 1 );
        close $client;
    }

    return wait_for_exit($listener);
}

# Waits for the second connection, but only for a while, so that a request
# without a working timeout fails instead of hanging forever.
sub wait_for_exit {
    my ($listener) = @_;
    return IO::Select->new($listener)->can_read(5);
}

1;
