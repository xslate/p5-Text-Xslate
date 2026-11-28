#!perl
# A Perl warning raised in a function called from an included template
# crashed the XS backend (SIGSEGV) with verbose >= 3: the frame of the
# included template had no name, and _warn dereferenced it.
use strict;
use warnings;
use Test::More;

use Text::Xslate;

my @warnings;
my $tx = Text::Xslate->new(
    verbose      => 3,
    cache        => 0,
    path         => [{
        'main.tx'  => ': include "inc.tx"',
        'inc.tx'   => '<: f() :>',
        'macro.tx' => ": macro m -> { f() }\n: include \"inc.tx\"\n<: m() :>",
    }],
    function     => { f => sub { my $undef; return 'x' . $undef } },
    warn_handler => sub { push @warnings, @_ },
);

for my $file (qw(main.tx macro.tx)) {
    @warnings = ();
    my $out = $tx->render($file, {});
    like $out, qr/x/, "$file is rendered";
    ok scalar(@warnings), "$file: the warning is reported";
    like join('', @warnings), qr/uninitialized/, "$file: the warning has the message";
}

done_testing;
