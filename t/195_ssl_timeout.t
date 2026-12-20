#!perl

# Tests that https requests time out when the server stops responding, using the
# local server in t/BrokenSSLServer.pm.

use strict;
use warnings;

use IO::Socket::INET;
use Test::More 0.88;

use HTTP::Tiny;

plan skip_all => "Only run if HTTP::Tiny->can_ssl()"
  unless HTTP::Tiny->can_ssl;

our $TODO = "reads from a TLS socket block without a timeout";

like( post_to("never_answer")->{content},
    qr/^Timed out while waiting for socket to become ready for reading/,
    "HTTP::Tiny returns a timeout error when the server goes silent after the TLS handshake" );

like( post_to("send_partial_record")->{content},
    qr/^Timed out while waiting for socket to become ready for reading/,
    "HTTP::Tiny returns a timeout error when the server goes silent in the middle of a TLS record" );

$TODO = "writes to a TLS socket block without a timeout";
like( post_to( "never_read", { content => "x" x 20_000_000 } )->{content},
    qr/^Timed out while waiting for socket to become ready for writing/,
     "HTTP::Tiny returns a timeout error when the server doesn't read the request" );

undef $TODO;

is( post_to( "reset", { data_callback => sub { sleep 2 } } )->{status},
    200, "HTTP::Tiny returns a complete response when the server resets the connection after it" );

done_testing;

sub post_to {
    my ( $behavior, $args ) = @_;

    open my $server_fh, qq{"$^X" -It -MBrokenSSLServer -e "run_server('$behavior')" |}
      or die "Could not start the server: $!";
    my $port = <$server_fh>;
    $port =~ s/\s+//g;

    # no keep_alive, because the reset test needs HTTP::Tiny to close the connection
    my $response = HTTP::Tiny   #
        ->new( timeout => 1, verify_SSL => 0, keep_alive => 0, no_proxy => "127.0.0.1" )
     ->post( "https://127.0.0.1:$port/", $args || {} );

    # server exits on a second connection
    IO::Socket::INET->new( PeerAddr => '127.0.0.1', PeerPort => $port );
    close $server_fh;

    return $response;
}
