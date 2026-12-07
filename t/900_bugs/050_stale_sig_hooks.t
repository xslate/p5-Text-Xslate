#!perl
# The XS backend remembered the caller's $SIG{__DIE__} / $SIG{__WARN__}
# in render() without holding a reference to it, and _die / _warn put that
# pointer back into PL_diehook / PL_warnhook even after the render that
# remembered it had finished. Perl code that then assigned or localized the
# hook freed it once too often, or the hook was called after it had been
# freed ("Attempt to free unreferenced scalar", "panic: attempt to copy
# freed scalar", SIGSEGV).
# Seen with Carp::Always (which localizes $SIG{__DIE__} in its handler) and
# a web framework rendering a missing error page under local $SIG{__DIE__}.
use strict;
use warnings;
use Test::More;

use Text::Xslate;

my $freed = qr/unreferenced|freed|uninitialized/;

note 'die hook remembered by an earlier render';
{
    my $called = 0;
    local $SIG{__DIE__} = sub { local $SIG{__DIE__}; $called++; die @_ };
    my $tx = Text::Xslate->new(path => [ { 'page.tx' => 'ok' } ], cache => 0);
    is $tx->render('page.tx'), 'ok', 'first render remembers the die hook';

    for my $i (1 .. 5) {
        my $ok = eval { local $SIG{__DIE__}; $tx->render('missing.tx'); 1 };
        ok !$ok, "missing template dies ($i)";
        like $@, qr/missing\.tx/, "the error names the template ($i)";
    }
    is $called, 0, 'the localized-away die hook is not called';

    is $tx->render('page.tx'), 'ok', 'still renders afterwards';
    eval { die "plain\n" };
    is $@, "plain\n", 'the die hook still works after the failed renders';
    is $called, 1, '... and was called once';
}

note 'warn hook remembered by a nested render';
{
    my @warnings;
    local $SIG{__WARN__} = sub { push @warnings, @_ };

    my $tx;
    $tx = Text::Xslate->new(
        cache    => 0,
        path     => [ {
            'outer.tx' => '<: inner() :>|<: d() :>|<: w() :>',
            'inner.tx' => 'in',
        } ],
        function => {
            # the nested render remembers this hook; the %SIG element that
            # holds it is freed when the local scope ends
            inner => sub {
                local $SIG{__WARN__} = sub { local $SIG{__WARN__}; warn @_ };
                return $tx->render('inner.tx');
            },
            # an exception in a function is reported as a warning
            d => sub { die "from a template function\n" },
            w => sub { warn "plain warning\n"; return 'w' },
        },
    );

    for my $i (1 .. 5) {
        @warnings = ();
        my $stderr = '';
        my $out = do {
            open local *STDERR, '>', \$stderr or die $!;
            $tx->render('outer.tx');
        };
        my $all = join '', @warnings, $stderr;
        is $out, 'in||w', "outer template is rendered ($i)";
        like $all, qr/from a template function/,
            "the function's error is reported ($i)";
        like $all, qr/plain warning/, "the function's warning is reported ($i)";
        unlike $all, $freed, "no freed hook is used ($i)";
    }
}

note 'die hook that is still the current one';
{
    my @seen;
    local $SIG{__DIE__} = sub { push @seen, $_[0] };
    my $tx = Text::Xslate->new(path => [ { 'page.tx' => 'ok' } ], cache => 0);
    is $tx->render('page.tx'), 'ok', 'first render';

    for my $i (1 .. 3) {
        @seen = ();
        ok !eval { $tx->render('missing.tx'); 1 }, "missing template dies ($i)";
        like $@, qr/missing\.tx/, "... with the error ($i)";
        ok scalar(@seen), "the current die hook is called ($i)";
        like join('', @seen), qr/missing\.tx/, "... with the error ($i)";
    }
}

done_testing;
